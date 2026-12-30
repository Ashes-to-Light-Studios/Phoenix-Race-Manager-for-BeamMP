-- Headless test for THE LIGHTS in lua/ge/extensions/raceManager/lights.lua.
--
-- The Lights app draws one light and is told it on RaceManagerLights. What is
-- pinned here is which light, when, and that it is pushed only when it moves:
-- the app is meant to cost nothing, and a push per broadcast would be three a
-- second for a light that changes a few times a race.
--
-- The sounds ride the same transitions, so they are checked beside them.
--
-- Run from the repo root: lua5.3 tests/lights_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- ---------------------------------------------------------------------------
-- BeamNG / BeamMP stubs
-- ---------------------------------------------------------------------------
local hooks    = {}
local handlers = {}
local sounds   = {}

local veh = { id = 7, x = 0, y = 0, z = 0, hx = 0, hy = 1, speed = 0 }
-- The vehicle VM, as far as the lift probe goes: it answers with the throttle.
local vm = { throttle = 0 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = self.hx, y = self.hy, z = 0 } end
function veh:getVelocity() return { x = 0, y = self.speed, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z) self.x, self.y, self.z = x, y, z end
function veh:queueLuaCommand(cmd)
  if cmd:find('onLiftThrottle', 1, true) then raceManager.onLiftThrottle(vm.throttle) end
end
function veh:setMeshAlpha() end

be               = { getPlayerVehicle = function () return veh end }
getPlayerVehicle = function (_) return veh end
getAllVehicles   = function () return { veh } end
beamng_version   = '0.39.0.0'

vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log  = function () end
guihooks = { trigger = function (e, p) hooks[#hooks + 1] = { event = e, payload = p } end }
Engine = { Audio = { playOnce = function (channel, event)
  sounds[#sounds + 1] = { channel = channel, event = event }
end } }

MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function () end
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
raceManager = RM          -- the VM calls back through the extension's global name
RM.onExtensionLoaded()

-- ---------------------------------------------------------------------------
-- Harness helpers
-- ---------------------------------------------------------------------------
local function lightPushes()
  local out = {}
  for _, h in ipairs(hooks) do
    if h.event == 'RaceManagerLights' then out[#out + 1] = h.payload end
  end
  return out
end
local function lastLight()
  local p = lightPushes()
  return p[#p]
end
local function reset() hooks = {}; sounds = {} end
local function lastSound() return sounds[#sounds] and sounds[#sounds].event end

local base = { totalLaps = 5, maxResets = -1, drivers = {}, sessionKind = 'race' }
local function serverState(t)
  local s = { rmProtocol = 2 }
  for k, v in pairs(base) do s[k] = v end
  for k, v in pairs(t) do s[k] = v end
  handlers['RM_Update'](s)
end
local function countdown(n) handlers['RM_Countdown']({ count = n }) end

-- ---------------------------------------------------------------------------
-- The countdown: red builds in, GO is green
-- ---------------------------------------------------------------------------
serverState({ phase = 'grid' })
check(lastLight() and lastLight().light == 'grid', 'the grid shows the gantry, unlit')

reset()
serverState({ phase = 'countdown' })
check(#lightPushes() == 0, 'grid to countdown is the same light, so nothing is pushed')

for _, n in ipairs({ 3, 2, 1 }) do
  reset()
  countdown(n)
  check(lastLight() and lastLight().light == 'count' .. n, 'count ' .. n .. ' is its own light')
  check(lastSound() == 'event:UI_Countdown1', 'and beeps (' .. n .. ')')
end
reset()
countdown(0)
check(lastLight() and lastLight().moment == 'go', 'GO is a moment')
check(lastLight() and lastLight().hold == 3, 'held for three seconds by the app')
check(lastSound() == 'event:UI_CountdownGo', 'with the start tone')

reset()
serverState({ phase = 'racing', flag = 'green' })
check(lastLight() and lastLight().light == 'off' and lastLight().moment == nil,
  'racing under green after GO is dark, with no second green')
reset()
serverState({ phase = 'racing', flag = 'green' })
serverState({ phase = 'racing', flag = 'green' })
check(#lightPushes() == 0, 'repeated broadcasts of the same state push nothing')
check(#sounds == 0, 'and play nothing')

-- ---------------------------------------------------------------------------
-- Behind the pace car GO is not a green
-- ---------------------------------------------------------------------------
serverState({ phase = 'finished' })
serverState({ phase = 'countdown', paceLap = true })
countdown(3); countdown(2); countdown(1)
reset()
countdown(0)
check(lastLight() and lastLight().moment == nil,
  'a pace-lap start has no GO moment: the formation lap is not racing')
check(lastSound() == 'event:UI_Countdown1', 'just a beep for the release')

reset()
serverState({ phase = 'racing', flag = 'yellow', paceLap = true, pacing = true })
check(lastLight() and lastLight().light == 'pace', 'the pace lap has its own light')

-- THE DERBY'S GO IS ALWAYS A GREEN, whatever the race's pace-lap rule says.
serverState({ phase = 'waiting', paceLap = true })
handlers['RM_DerbyCountdown']({ count = 1 })
check(lastLight() and lastLight().light == 'count1', 'the derby countdown lights the gantry')
reset()
handlers['RM_DerbyCountdown']({ count = 0 })
check(lastLight() and lastLight().moment == 'go', 'and its GO is green with a pace lap armed for races')
serverState({ phase = 'racing', flag = 'yellow', paceLap = true, pacing = true })

-- ---------------------------------------------------------------------------
-- GET READY, then the green
-- ---------------------------------------------------------------------------
reset()
serverState({ phase = 'racing', flag = 'yellow', paceLap = true, pacing = true, greenReady = true })
check(lastLight() and lastLight().light == 'ready', 'GET READY is its own light')
-- SILENT: it used to beep the countdown's beep, and drivers went on it.
check(#sounds == 0, 'and it makes no sound: the start tone belongs to the green')

reset()
serverState({ phase = 'racing', flag = 'green', paceLap = true })
check(lastLight() and lastLight().light == 'off', 'the green leaves nothing standing')
check(lastLight() and lastLight().moment == 'green', 'but flashes the green as a moment')
check(lastLight() and lastLight().hold == 4, 'for four seconds')
check(lastSound() == 'event:UI_CountdownGo', 'with the start tone')

-- ---------------------------------------------------------------------------
-- The caution and the restart
-- ---------------------------------------------------------------------------
reset()
serverState({ phase = 'racing', flag = 'yellow', cautionPending = true })
check(lastLight() and lastLight().light == 'cautionBack', 'a caution called: race back to the line')
serverState({ phase = 'racing', flag = 'yellow', caution = true })
check(lastLight() and lastLight().light == 'caution', 'then the frozen caution')
serverState({ phase = 'racing', flag = 'yellow', caution = true, restartPending = true })
check(lastLight() and lastLight().light == 'restart', 'then the restart this lap')
reset()
serverState({ phase = 'racing', flag = 'yellow', caution = true, restartPending = true,
  greenReady = true })
check(lastLight() and lastLight().light == 'readyRestart',
  'GET READY on the run in beats the caution, keeping the restart lamps')
check(#sounds == 0, 'and is silent here too')
reset()
serverState({ phase = 'racing', flag = 'green' })
check(lastLight() and lastLight().moment == 'green', 'and the restart is a green flag')

-- ---------------------------------------------------------------------------
-- The red flag beats everything, and lifting it is a green
-- ---------------------------------------------------------------------------
reset()
serverState({ phase = 'racing', flag = 'red', caution = true })
check(lastLight() and lastLight().light == 'red', 'a red flag is red, caution or not')
check(lastSound() == 'event:>UI>Main>Cancel', 'with a stop tone')
reset()
serverState({ phase = 'racing', flag = 'green' })
check(lastLight() and lastLight().moment == 'green', 'lifting the red is a green flag')

-- A session ending from under a held light is not a green.
serverState({ phase = 'racing', flag = 'yellow', pacing = true })
reset()
serverState({ phase = 'finished', flag = 'green' })
check(lastLight() and lastLight().light == 'off' and lastLight().moment == nil,
  'a session ended during the pace lap shows no green')
check(#sounds == 0, 'and plays nothing')

-- ---------------------------------------------------------------------------
-- This driver's own flags
-- ---------------------------------------------------------------------------
serverState({ phase = 'racing', flag = 'green', drivers = { { id = 1, name = 'Me' } } })
reset()
serverState({ phase = 'racing', flag = 'green', drivers = { { id = 1, name = 'Me', blue = true } } })
check(lastLight() and lastLight().moment == 'blue', 'the blue flag reaches the lights')
reset()
RM.lightsMoment('white')
check(lastLight() and lastLight().moment == 'white' and lastLight().hold == 4,
  'the white flag is a four second moment')
reset()
RM.lightsMoment('nonsense')
check(#lightPushes() == 0, 'an unknown moment pushes nothing')

-- ---------------------------------------------------------------------------
-- The drag tree
-- ---------------------------------------------------------------------------
serverState({ phase = 'waiting', drivers = {} })
reset()
RM.lightsTree({ stage = 'staged', lane = 2, dial = 9.8, prestaged = true, staged = false })
check(lastLight() and lastLight().light == 'tree', 'a lit tree takes the lights over')
check(lastLight() and lastLight().tree.lane == 2, 'and carries the lane')
check(#sounds == 0, 'staging is silent')
for _, st in ipairs({ 'amber1', 'amber2', 'amber3' }) do
  reset()
  RM.lightsTree({ stage = st, lane = 2, prestaged = true, staged = true })
  check(lastLight() and lastLight().tree.stage == st, st .. ' is pushed')
  check(lastSound() == 'event:UI_Countdown1', st .. ' beeps')
end
reset()
RM.lightsTree({ stage = 'green', lane = 2 })
check(lastSound() == 'event:UI_CountdownGo', 'the green bulb has the start tone')
reset()
RM.lightsTree({ stage = 'off' })
check(lastLight() and lastLight().light == 'off' and lastLight().tree == nil,
  'the tree going out gives the lights back')

-- ---------------------------------------------------------------------------
-- THE LIFT METER: a lift owed lights the meter, pushed as it moves
-- ---------------------------------------------------------------------------
local LIFT = { enabled = true, warnings = 0, type = 'lift', penaltySec = 5, liftSec = 3,
  liftWindow = 30, maxGates = 2 }
local function frames(secs, step)
  step = step or 0.05
  for _ = 1, math.floor(secs / step + 0.5) do RM.onUpdate(step) end
end
local function liftRow(t, extra)
  local me = { id = 1, name = 'Me', status = 'racing' }
  for k, v in pairs(t or {}) do me[k] = v end
  local st = { phase = 'racing', flag = 'green', cpSkip = LIFT, drivers = { me } }
  for k, v in pairs(extra or {}) do st[k] = v end
  serverState(st)
end
serverState({ phase = 'waiting', drivers = {} })
liftRow()
veh.speed, vm.throttle = 30, 1
reset()
liftRow({ liftOwed = 1, liftWindowLeft = 30 })
frames(0.2)
local L = lastLight()
check(L and L.light == 'lift', 'a lift owed lights the meter')
check(L and L.lift and L.lift.full == 3 and L.lift.left == 3, 'full and untouched while the throttle is on')
check(L and L.lift and L.lift.st == 'wait', 'waiting on the driver to lift')
check(L and L.lift and L.lift.win and L.lift.win > 29 and L.lift.win <= 30,
  'with the serve window, counted down between broadcasts')
reset()
frames(1.0)
check(#lightPushes() <= 1, 'nothing moving, nothing pushed (the window ticks in whole seconds)')

vm.throttle = 0
reset()
frames(1.0)
local pushes = lightPushes()
check(#pushes >= 5 and #pushes <= 11, 'lifting: the meter is pushed at most ten times a second ('
  .. #pushes .. ')')
L = lastLight()
check(L and L.lift and L.lift.st == 'lifting', 'the meter says the driver is lifting')
check(L and L.lift and L.lift.left > 1.8 and L.lift.left < 2.2, 'and how much is left (about 2s)')

-- The window pauses with the field, as the server's does.
liftRow({ liftOwed = 1, liftWindowLeft = 20, cautionDown = 0 }, { caution = true, flag = 'yellow' })
check(lastLight() and lastLight().light == 'caution', 'a caution outranks the meter')
frames(2.0)
reset()
liftRow({ liftOwed = 1, liftWindowLeft = 20 })
L = lastLight()
check(L and L.light == 'lift' and L.lift.win == 20, 'back to the meter at the window the server holds')
-- THE GREEN IS NOT LOST TO A PENALTY: the caution ending is the green flag,
-- with its tone, for a driver who owes a lift as for everybody else.
check(L and L.moment == 'green' and L.hold == 4, 'the caution ending is still the green flag')
check(lastSound() == 'event:UI_CountdownGo', 'with the start tone')

-- A hazard yellow is about the whole field: it outranks the meter too.
liftRow({ liftOwed = 1, liftWindowLeft = 20 }, { flag = 'yellow' })
frames(0.2)
check(lastLight() and lastLight().light == 'yellow', 'a hazard yellow outranks the meter')
reset()
liftRow({ liftOwed = 1, liftWindowLeft = 20 })
frames(0.2)
check(lightPushes()[1] and lightPushes()[1].light == 'lift' and lightPushes()[1].moment == 'green',
  'and its end is a green, back to the meter')

-- Throttle on: the meter holds what is served, waiting on the driver to lift.
local before = lastLight() and lastLight().lift and lastLight().lift.left
vm.throttle = 1
reset()
frames(0.5)
L = lastLight()
check(before and before < 3 and L and L.lift and L.lift.st == 'wait'
  and math.abs(L.lift.left - before) < 0.15, 'throttle on: the meter holds, not restarted')

-- Two owed: the meter says one more.
liftRow({ liftOwed = 2, liftWindowLeft = 20 })
frames(0.2)
check(lastLight() and lastLight().lift and lastLight().lift.more == 1, 'one more owed after this')

-- Served: the moment, then the light goes out when the server catches up.
liftRow({ liftOwed = 1, liftWindowLeft = 20 })
vm.throttle = 0
reset()
frames(3.3)
local served = false
for _, p in ipairs(lightPushes()) do
  if p.moment == 'liftServed' and p.hold == 2 then served = true end
end
check(served, 'a served lift is a two second moment')
liftRow()
frames(0.2)
check(lastLight() and lastLight().light == 'off', 'and nothing is left standing')
reset()
frames(1.0)
check(#lightPushes() == 0, 'nothing owed: the meter costs nothing')
vm.throttle = 1

-- ---------------------------------------------------------------------------
-- THE BLACK FLAG: this driver's own standing light, under the field's
-- ---------------------------------------------------------------------------
reset()
liftRow({ blackFlag = 10, blackBy = 4 })
L = lastLight()
check(L and L.light == 'black' and L.black and L.black.sec == 10 and L.black.by == 4,
  'a black flag is a standing light, with its seconds and lap')
reset()
liftRow({ blackFlag = 10, blackBy = 4 })
check(#lightPushes() == 0, 'the same flag again pushes nothing')
liftRow({ blackFlag = 15, blackBy = 6 })
check(lastLight() and lastLight().black and lastLight().black.by == 6,
  'one added to it moves the lap without a new light')
liftRow({ blackFlag = 10, blackBy = 4, cautionDown = 0 }, { caution = true, flag = 'yellow' })
check(lastLight() and lastLight().light == 'caution', 'a caution outranks it')
reset()
liftRow({ blackFlag = 10, blackBy = 4 })
check(lastLight() and lastLight().light == 'black' and lastLight().moment == 'green',
  'and its end is the green flag, back to the black flag')
check(lastSound() == 'event:UI_CountdownGo', 'with the start tone')
liftRow({ blackFlag = 10, blackBy = 4, liftOwed = 1, liftWindowLeft = 20 })
frames(0.2)
check(lastLight() and lastLight().light == 'lift', 'a lift being served shows over it')
liftRow()
frames(0.2)
check(lastLight() and lastLight().light == 'off', 'served or withdrawn, the light goes out')

-- ---------------------------------------------------------------------------
-- TRACK LIMITS: a flag of our own, once the server has ruled
-- ---------------------------------------------------------------------------
do
  local function limitRow(t, cost)
    local skips = {}
    for k, v in pairs(LIFT) do skips[k] = v end
    skips.type = cost or 'time'
    reset()
    liftRow(t, { cpSkip = skips, trackLimits = { enabled = true, warnings = 2, keep = 65 } })
    return lastLight()
  end
  limitRow()
  local p = limitRow({ limitWarn = 1, limitHits = 1 })
  check(p and p.moment == 'limits' and p.hold == 5 and p.limits.warn == 1 and p.limits.of == 2,
    'a warning flies the flag, with the count')
  check(#sounds == 0, 'and makes no sound')
  check(limitRow({ limitWarn = 1, limitHits = 1 }) == nil, 'once')
  p = limitRow({ limitWarn = 2, limitHits = 2 })
  check(p and p.limits.warn == 2, 'the next one again')
  p = limitRow({ limitWarn = 2, limitHits = 3 })
  check(p and p.moment == 'limits' and p.limits.warn == nil and p.limits.sec == LIFT.penaltySec
    and p.limits.lift == nil, 'past the warnings it says the seconds')
  p = limitRow({ limitWarn = 2, limitHits = 4 }, 'lift')
  check(p and p.limits.lift == true and p.limits.sec == nil and p.hold == 2,
    'or the lift, and makes way for its meter sooner')
  p = limitRow({ limitWarn = 2, limitHits = 5 }, 'liftAndTime')
  check(p and p.limits.lift == true and p.limits.sec == LIFT.penaltySec, 'or both')
  p = limitRow()
  check(p == nil or p.moment == nil, 'the tallies going back to none is not one')

  -- A reload mid-race: the first row is where it starts counting from.
  package.loaded['raceManager/lights'] = nil
  local fresh = require('raceManager/lights')
  local no = function () return false end
  local s = { phase = 'racing', raceFlag = 'green', slow = { racingBack = no }, letBy = function () end,
    lift = {}, cpRow = { limitHits = 3, limitWarn = 2 }, cpSkip = { type = 'time', penaltySec = 5 },
    limits = { rule = { warnings = 2 } } }
  fresh.init({ session = s, derby = {}, pit = {}, cutLap = no, pacedStart = no })
  reset()
  fresh.lightsSync()
  check(#lightPushes() == 0, 'after a reload an old one is not flown again')
  s.cpRow = { limitHits = 4, limitWarn = 2 }
  fresh.lightsSync()
  check(lastLight() and lastLight().moment == 'limits', 'a new one is')
end
liftRow()
reset()
RM.lightsMoment('dsq')
check(lastLight() and lastLight().moment == 'dsq' and lastLight().hold == 6,
  'a disqualification is a six second moment')

-- ---------------------------------------------------------------------------
-- Passed under caution: who to let by, until they are
-- ---------------------------------------------------------------------------
local function owing(names, t)
  local s = { phase = 'racing', flag = 'yellow', caution = true,
    drivers = { { id = 1, name = 'Me', status = 'racing', cautionDown = 0, ucPassed = names } } }
  for k, v in pairs(t or {}) do s[k] = v end
  serverState(s)
end
owing('Bob')
check(lastLight().light == 'letby' and lastLight().letby == 'Bob', 'a pass under caution names who to let by')
reset()
owing('Bob')
check(#lightPushes() == 0, 'pushed once, not on every broadcast')
owing('Bob, Cara')
check(#lightPushes() == 1 and lastLight().letby == 'Bob, Cara', 'and again when the names change')
owing('Bob', { restartPending = true })
check(lastLight().light == 'letby', 'a restart called does not take it down')
owing('Bob', { flag = 'red' })
check(lastLight().light == 'red', 'a red flag does')
owing(nil)
check(lastLight().light == 'caution', 'given back, the caution again')

-- ---------------------------------------------------------------------------
-- A pit stop: the countdown over everything but a red, then GO
-- ---------------------------------------------------------------------------
handlers['RM_ApplyLayout']({ name = 'pits', width = 20, height = 10,
  checkpoints = { {x=0,y=500,z=0,hx=0,hy=1}, {x=0,y=900,z=0,hx=0,hy=1} },
  pits = { {x=0,y=0,z=0,hx=0,hy=1} } })
veh.x, veh.y, veh.speed = 0, 0, 0
owing(nil)
reset()
frames(0.3)
check(lastLight() and lastLight().light == 'pit', 'stopped in a stall under a caution, the light is the countdown')
local first = lastLight() and lastLight().pit and lastLight().pit.left or 0
check(first > 1, 'with the seconds left (got ' .. tostring(first) .. ')')
reset()
frames(1)
local n = #lightPushes()
check(n >= 5 and n <= 11, 'pushed at most ten times a second (got ' .. n .. ')')
check(lastLight().pit.left < first, 'counting down')
owing(nil, { flag = 'red' })
check(lastLight().light == 'red', 'a red goes over it')
owing(nil)
check(lastLight().light == 'pit', 'and lifted, the countdown is back')
reset()
serverState({ phase = 'racing', flag = 'green' })
check(lastSound() == 'event:UI_CountdownGo', 'a green during the stop still sounds')
check(lastLight().light == 'pit', 'and the countdown stays up')
owing(nil)
reset()
frames(60)
local went = nil
for _, p in ipairs(lightPushes()) do if p.moment == 'pitGo' then went = p end end
check(went and went.light == 'caution' and went.hold == 2, 'released: GO, over the caution')
check(lastLight().light == 'caution' and lastLight().pit == nil, 'and the countdown is gone')
serverState({ phase = 'racing', flag = 'green' })

-- ---------------------------------------------------------------------------
-- Over the pit lane speed: SLOW DOWN is the driver's own, and its end no green
-- ---------------------------------------------------------------------------
handlers['RM_ApplyLayout']({ name = 'gated pits', width = 20, height = 10,
  checkpoints = { {x=0,y=500,z=0,hx=0,hy=1}, {x=0,y=900,z=0,hx=0,hy=1} },
  pits     = { {x=-50,y=200,z=0,hx=0,hy=1} },
  pitEntry = { {x=-50,y=0,z=0,hx=0,hy=1} },
  pitExit  = { {x=-50,y=400,z=0,hx=0,hy=1} } })
do
  local function pitState(t)
    local s = { phase = 'racing', flag = 'green',
      pitSpeed = { v = 40, unit = 'mph', limiter = true, radius = 15 },
      cautionSpeed = { v = 50, unit = 'mph', warn = true, limiter = true },
      drivers = { { id = 1, name = 'Me', status = 'racing', cautionDown = t and t.caution and 0 or nil } } }
    for k, v in pairs(t or {}) do s[k] = v end
    serverState(s)
  end
  local function drive(y, speed)
    veh.speed = speed
    local from = veh.y
    for i = 1, 10 do veh.y = from + (y - from) * i / 10; RM.onUpdate(0.05) end
  end
  local function greens()
    local n = 0
    for _, p in ipairs(lightPushes()) do if p.moment == 'green' then n = n + 1 end end
    return n
  end
  local function enter(t)
    pitState(t)
    veh.x, veh.y = -50, -30
    frames(0.1)
    drive(20, 30)
    frames(1)
  end

  enter()
  check(lastLight() and lastLight().light == 'slow', 'over the pit lane speed, the light is SLOW DOWN')
  reset()
  veh.speed = 10
  frames(1)
  check(lastLight() and lastLight().light == 'off' and greens() == 0,
    'down to the pit lane speed: the light goes out, and that is no green')
  check(#sounds == 0, 'and nothing sounds')

  veh.speed = 30
  frames(1)
  check(lastLight().light == 'slow', '(over it again)')
  reset()
  drive(420, 30)
  frames(0.5)
  check(lastLight() and lastLight().light == 'off' and greens() == 0 and #sounds == 0,
    'out through the pit exit still over it: no green either')

  -- A real green is not lost to it: heard as it falls, with SLOW DOWN left up
  -- for a car still over the speed, as a pit stop's countdown is.
  enter({ caution = true, flag = 'yellow' })
  check(lastLight().light == 'slow', 'under a caution too, over the pit lane speed is SLOW DOWN')
  reset()
  veh.speed = 10
  frames(1)
  check(lastLight() and lastLight().light == 'caution' and greens() == 0,
    'down to it, the caution again and no green')
  veh.speed = 30
  frames(1)
  reset()
  pitState()
  check(greens() == 1 and lastSound() == 'event:UI_CountdownGo',
    'the green falls on a car over the pit lane speed: shown and heard as it falls')
  check(lastLight() and lastLight().light == 'slow', 'with SLOW DOWN still up')
  reset()
  veh.speed = 10
  frames(1)
  check(lastLight() and lastLight().light == 'off' and greens() == 0 and #sounds == 0,
    'and not a second time as it slows')

  -- Called while the car is over the pit lane speed: the light does not move.
  veh.speed = 30
  frames(1)
  pitState({ caution = true, flag = 'yellow' })
  reset()
  pitState()
  check(greens() == 1, 'a caution called and ended all under SLOW DOWN is still a green')

  veh.speed = 10
  frames(1)
  pitState({ caution = true, flag = 'yellow' })
  reset()
  pitState()
  check(greens() == 1 and lastLight().light == 'off', 'at the pit lane speed, the green is the green')
  veh.x, veh.y, veh.speed = 0, 20, 0
  frames(0.2)
end

-- ---------------------------------------------------------------------------
-- A derby: both countdowns, and the ruling
-- ---------------------------------------------------------------------------
do
  serverState({ phase = 'waiting' })
  local function derbyState(phase, status, reason)
    handlers['RM_DerbyUpdate']({ rmProtocol = 2, derbyPhase = phase, oobLimit = 5, demoLimit = 10,
      boundary = { {x=-50,y=-50,z=0}, {x=50,y=-50,z=0}, {x=50,y=50,z=0}, {x=-50,y=50,z=0} },
      startPositions = {}, players = { { id = 1, name = 'A', status = status, reason = reason } } })
  end
  local function moments(kind)
    local n = 0
    for _, p in ipairs(lightPushes()) do if p.moment == kind then n = n + 1 end end
    return n
  end
  local function fresh()
    derbyState('idle', 'alive')
    veh.x, veh.y, veh.speed = 0, 0, 10
    derbyState('running', 'alive')
    frames(6)
    reset()
  end

  fresh()
  frames(3)
  check(#lightPushes() == 0, 'driving inside the arena, nothing is pushed')
  veh.x = 80
  frames(0.3)
  check(lastLight() and lastLight().light == 'derbyOut', 'outside the arena, the light is the countdown back')
  local left = lastLight() and lastLight().warn and lastLight().warn.left or 0
  check(left > 4 and left <= 5, 'with the seconds left (got ' .. tostring(left) .. ')')
  reset()
  frames(1)
  local n = #lightPushes()
  check(n >= 5 and n <= 11, 'pushed at most ten times a second (got ' .. n .. ')')
  check(n > 0 and lastLight().warn.left < left, 'counting down')
  check(#sounds == 0, 'and it is silent')
  veh.x = 0
  frames(0.1)
  check(lastLight().light == 'off' and lastLight().warn == nil, 'back inside, it goes out')

  fresh()
  veh.speed = 0
  frames(9)
  check(#lightPushes() == 0, 'stopped inside the grace, nothing yet')
  frames(2)
  check(lastLight() and lastLight().light == 'derbyStop', 'stopped past it, the light is that countdown')
  check(lastLight() and lastLight().warn and lastLight().warn.left > 8, 'with its own seconds')
  veh.x = 80
  frames(0.2)
  check(lastLight().light == 'derbyOut', 'outside as well, outside is the one shown')

  fresh()
  veh.speed = 0
  frames(21)
  check(lastLight() and lastLight().light == 'off', 'run out, the countdown is gone')
  reset()
  derbyState('running', 'eliminated', 'Demolished')
  check(moments('demolished') == 1 and lastLight().hold == 6, 'ruled demolished: said for six seconds')
  derbyState('running', 'eliminated', 'Demolished')
  derbyState('finished', 'eliminated', 'Demolished')
  check(moments('demolished') == 1, 'once')

  fresh()
  veh.x = 80
  frames(6)
  derbyState('running', 'eliminated', 'Disqualified')
  check(moments('dsq') == 1 and moments('demolished') == 0, 'counted out of the arena is DISQUALIFIED')

  derbyState('idle', 'alive')
  reset()
  derbyState('running', 'eliminated', 'Demolished')
  check(moments('demolished') == 0, 'a derby already lost when it is first heard of says nothing')
  derbyState('idle', 'alive')
  veh.x, veh.y, veh.speed = 0, 20, 0
end

-- ---------------------------------------------------------------------------
-- Sound off, and a resend
-- ---------------------------------------------------------------------------
RM.lightsSetSound(false)
reset()
serverState({ phase = 'countdown' })
countdown(3); countdown(0)
check(#sounds == 0, 'with sound off nothing plays')
check(lastLight() and lastLight().moment == 'go', 'and the lights still work')
RM.lightsSetSound(true)

reset()
RM.lightsResend()
check(#lightPushes() == 1 and lastLight().moment == nil,
  'a resend sends the standing light without replaying a moment')

if fails == 0 then
  print(string.format('lights_test: %d checks, 0 failures', checks))
else
  print(string.format('lights_test: %d FAILURES of %d checks', fails, checks))
  os.exit(1)
end
