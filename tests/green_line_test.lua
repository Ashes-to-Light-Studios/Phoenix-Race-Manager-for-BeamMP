-- The green before a wide line, client and server together: the real extension
-- drives and reports, the real plugin judges.
--
-- The green point was compared with the distance to the CENTER of the gate. A car
-- crossing a 44 m line 12 m off the middle never read less than 12 m, so the
-- green waited for the crossing. It is judged on the distance to the line now,
-- and a car on the run to it reports often enough to be seen short of it.
--
-- Run from the repo root: lua tests/green_line_test.lua

local check, done = dofile('tests/lib/check.lua')('green_line_test')
local car = dofile('tests/lib/client.lua')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Driver' })

local log = {}
print = function (msg) log[#log + 1] = tostring(msg) end
local function logged(pat)
  for _, line in ipairs(log) do if line:find(pat, 1, true) then return line end end
end

-- Where in its range the green is drawn (0 to 1): 5 m out at 0, 15 m at 1.
local draw = 0
local realRandom = math.random
math.random = function (...)
  if select('#', ...) == 0 then return draw end
  return realRandom(...)
end

local function encode(v)
  if type(v) ~= 'table' then return type(v) == 'string' and '"' .. v .. '"' or tostring(v) end
  local out = {}
  for k, x in pairs(v) do out[#out + 1] = '"' .. k .. '":' .. encode(x) end
  return '{' .. table.concat(out, ',') .. '}'
end

-- The two wired together. `oldClient` leaves out what an older one never sent.
local state, reports, oldClient = nil, {}, false
MP.TriggerClientEvent = function (target, event, payload)
  if event == 'RM_Update' then state = payload end
  if (target == 1 or target == -1) and car.handlers[event] then car.handlers[event](payload) end
end
TriggerServerEvent = function (event, payload)
  if event == 'RM_Lap' then return RM_onLap(1, encode(payload)) end
  if event ~= 'RM_Progress' then return end
  reports[#reports + 1] = payload
  local sent = {}
  for k, v in pairs(payload) do if not (oldClient and k == 'toLine') then sent[k] = v end end
  RM_onProgress(1, encode(sent))
end

S.boot()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')
RM_onPlayerJoin(0)
RM_onPlayerJoin(1)

-- A straight leg to the line: gate 1 at y = 100, the line at y = 200.
local LINE = 200
local function loadTrack(name, width, heading)
  RM_onEndRace(0)
  RM_onResetLeaderboard(0)
  RM_onSaveLayout(0, string.format('{"name":"%s","width":%d,"checkpoints":['
    .. '{"x":0,"y":100,"z":0,"hx":0,"hy":1},{"x":0,"y":%d,"z":0,%s}]}', name, width, LINE,
    heading or '"hx":0,"hy":1'))
  RM_onLoadLayout(0, '{"name":"' .. name .. '"}')
end

-- One frame at 60 a second, and the server's tick every sixth.
local frames = 0
local function step()
  car.RM.onUpdate(1 / 60)
  frames = frames + 1
  if frames % 6 == 0 then RM_Tick() end
end
local function wait(seconds) for _ = 1, seconds * 60 do step() end end

-- Back to the start of the lap, wide of both gates.
local function toStart(x)
  car.veh.x = 500; step()
  car.veh.y = 10; step()
  car.veh.x = x; step()
end

-- Drive to 5 m past the line at `speed` m/s, `x` off its middle. How far short
-- of the line the car was when `over()` came true (negative past it), or nil.
local function drive(x, speed, over)
  toStart(x)
  local at
  while car.veh.y < LINE + 5 do
    car.veh.y = car.veh.y + speed / 60
    step()
    if not at and over() then at = LINE - car.veh.y end
  end
  return at
end

local function paceLap(x, speed)
  RM_onEndRace(0)
  RM_onResetLeaderboard(0)
  RM_onSetSpectating(0, '{"spectating":true}')
  RM_onSetPaceLap(0, '{"enabled":true}')
  RM_onSetTotalLaps(0, '{"laps":20}')
  RM_onGenerateGrid(0)
  log, reports = {}, {}
  RM_onStartRace(0)
  assert(state.pacing == true, 'the pace lap did not start')
  wait(3)                                     -- past the client's double-fire guard
  return drive(x, speed, function () return state.pacing ~= true end)
end

-- Under caution, a lap driven, the restart called, and the run to it.
local function restart(x, speed)
  RM_onCaution(0)
  wait(3)
  drive(x, speed, function () return false end)
  assert(state.caution == true, 'no caution out')
  wait(3)
  RM_onRestart(0)
  assert(state.restartPending == true, 'the restart was not called')
  log = {}
  return drive(x, speed, function () return state.caution ~= true end)
end

-- Judged on reports GREEN_RUN_EVERY apart, so up to one of them late.
local function fellAt(at, point, speed)
  return at ~= nil and at <= point + 0.01 and at > point - speed * (0.05 + 2 / 60)
end
local CAUTION_SPEED = 50 * 0.44704            -- the caution speed as shipped, in m/s

-- ---------------------------------------------------------------------------
-- A 44 m line crossed 12 m off its middle
-- ---------------------------------------------------------------------------
loadTrack('Wide', 44)
for _, d in ipairs({ 0, 0.1, 0.8 }) do
  draw = d
  local point = 5 + 10 * d
  local at = paceLap(12, CAUTION_SPEED)
  check(fellAt(at, point, CAUTION_SPEED), string.format(
    'pace lap: the green drawn at %.0f m falls there (got %s)', point, tostring(at)))
  check(logged('GREEN FLAG at') and logged('m from the line') and not logged('no driver left'),
    'and not because the field had all crossed')
  local ready = logged('GET READY') or ''
  local readyAt = tonumber(ready:match('is (%d+)m from the line'))
  check(readyAt and readyAt <= 50 and readyAt > 50 - CAUTION_SPEED * 0.45, 'GET READY within 50 m: ' .. ready)

  at = restart(12, CAUTION_SPEED)
  check(fellAt(at, point, CAUTION_SPEED), string.format(
    'restart: the green drawn at %.0f m falls there (got %s)', point, tostring(at)))
  check(logged('RESTART at') and not logged('distance watch did not fire'),
    'and not because the leader had crossed')
end

-- ---------------------------------------------------------------------------
-- A leader fast enough to clear 5 m between two regular reports
-- ---------------------------------------------------------------------------
draw = 0
for _, speed in ipairs({ 30, 45, 60 }) do
  local at = paceLap(12, speed)
  check(fellAt(at, 5, speed) and at > 0, string.format(
    'pace lap at %d m/s: the green falls short of the line (got %s)', speed, tostring(at)))
  at = restart(12, speed)
  check(fellAt(at, 5, speed) and at > 0, string.format(
    'restart at %d m/s: the green falls short of the line (got %s)', speed, tostring(at)))
end

-- ---------------------------------------------------------------------------
-- What orders the cars has not moved, and the panel is not told more often
-- ---------------------------------------------------------------------------
do
  car.hooks = {}
  paceLap(12, CAUTION_SPEED)
  local near, far = 0, true
  for _, p in ipairs(reports) do
    -- Gate 1 cleared: on the leg to the line.
    if p.toLine and p.cp == 1 then
      far = far and math.abs(p.dist - math.sqrt(p.toLine ^ 2 + 12 ^ 2)) < 0.01
      if p.toLine < 50 then near = near + 1 end
    end
  end
  check(far, '`dist` is still to the center of the gate')
  check(near >= 20, 'extra reports go out on the run to the green (got ' .. near .. ')')
  local shown, sent = 0, #reports
  for _, h in ipairs(car.hooks) do if h.event == 'RaceManagerProgress' then shown = shown + 1 end end
  check(shown <= sent - 20, string.format('and the panel is not redrawn for them (%d of %d)', shown, sent))

  -- Racing past the line under green: the regular reports alone.
  reports = {}
  wait(3)
  drive(12, CAUTION_SPEED, function () return false end)
  near = 0
  for _, p in ipairs(reports) do if p.toLine and p.toLine < 50 then near = near + 1 end end
  check(near <= 9, 'under green there are no extra reports (got ' .. near .. ')')
end

-- ---------------------------------------------------------------------------
-- As before: a narrow line, a gate without a heading, an older client
-- ---------------------------------------------------------------------------
loadTrack('Narrow', 12)
draw = 0.5
do
  local at = paceLap(0, CAUTION_SPEED)
  check(fellAt(at, 10, CAUTION_SPEED), 'a narrow line: the green falls at its point (got ' .. tostring(at) .. ')')
  local same = true
  for _, p in ipairs(reports) do
    if p.toLine and p.cp == 1 then same = same and math.abs(p.toLine - p.dist) < 0.01 end
  end
  check(same, 'where the two distances are one number')
  at = restart(0, CAUTION_SPEED)
  check(fellAt(at, 10, CAUTION_SPEED), 'and at a restart (got ' .. tostring(at) .. ')')

  oldClient = true
  at = paceLap(0, CAUTION_SPEED)
  check(at and at <= 10 and at > 10 - CAUTION_SPEED * 0.2,
    'a client that sends no distance to the line is judged on `dist` (got ' .. tostring(at) .. ')')
  oldClient = false
end

loadTrack('No heading', 44, '"hx":0,"hy":0')
do
  paceLap(12, CAUTION_SPEED)
  local n, same = 0, true
  for _, p in ipairs(reports) do
    if p.toLine then n = n + 1; same = same and math.abs(p.toLine - p.dist) < 0.01 end
  end
  check(n > 0 and same, 'a gate without a heading is measured to its center')
end

-- ---------------------------------------------------------------------------
-- The white flag measures the same way
-- ---------------------------------------------------------------------------
-- 55 m off the middle of a 120 m line (the widest), the center is never within
-- the 50 m the flag shows at.
loadTrack('Widest', 120)
do
  RM_onSetPaceLap(0, '{"enabled":false}')
  RM_onSetSpectating(0, '{"spectating":true}')
  RM_onSetTotalLaps(0, '{"laps":2}')
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
  assert(state.phase == 'racing', 'the race did not start')
  wait(3)
  car.hooks = {}
  local function white()
    for _, h in ipairs(car.hooks) do
      if type(h.payload) == 'table' and h.payload.msg == 'WHITE FLAG' then return true end
    end
  end
  local at = drive(55, 30, white)
  check(at and at <= 50 and at > 49, 'the white flag shows 50 m before a line crossed at its edge (got '
    .. tostring(at) .. ')')
end

done()
