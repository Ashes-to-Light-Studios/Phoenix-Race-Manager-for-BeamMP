-- TRACK LIMITS: every tire off the paved track with the speed kept.
--
-- 1. The car (lua/vehicle/extensions/raceManager/trackLimits.lua): what its
--    tires touch, and when it says so.
-- 2. The client (lua/ge/extensions/raceManager/limits.lua): which times off are
--    an offence, with the car's own script running in a fake vehicle VM.
-- 3. The server (penalties.lua): warnings, then the checkpoint skips' penalty,
--    with that rule off.
--
-- Run from the repo root: lua tests/track_limits_test.lua

local check, done = dofile('tests/lib/check.lua')('track_limits_test')
local say = print

-- Ground numbers (the game's particles.json).
local TARMAC, RUBBER, DIRT, SANDY_ROAD, GRASS, CURB, AIR = 10, 4, 14, 17, 20, 29, -1

-- ===========================================================================
-- THE VEHICLE VM
-- ===========================================================================
local vm = { said = {}, wheels = { wheels = {} } }
local function ground(a, b, c, d)
  local ids = { a, b or a, c or a, d or a }
  for i = 1, 4 do
    local w = vm.wheels.wheels[i - 1] or { isBroken = false }
    vm.wheels.wheels[i - 1] = w
    -- The tire's own rubber can come first, with the ground second.
    if type(ids[i]) == 'table' then w.contactMaterialID1, w.contactMaterialID2 = ids[i][1], ids[i][2]
    else w.contactMaterialID1, w.contactMaterialID2 = ids[i], ids[i] == AIR and AIR or RUBBER end
  end
end
ground(TARMAC)

local NAME = 'raceManager_trackLimits'
vm.env = setmetatable({
  objectId = 7, wheels = vm.wheels,
  obj = { queueGameEngineLua = function (_, code) vm.said[#vm.said + 1] = code end },
}, { __index = _G })
vm.env.extensions = {
  load = function (name)
    assert(name == NAME, 'loads ' .. tostring(name))
    if vm.env[name] then return end
    vm.env[name] = assert(loadfile('lua/vehicle/extensions/raceManager/trackLimits.lua', 't', vm.env))()
    vm.env[name].onExtensionLoaded()
  end,
  unload = function (name) vm.env[name] = nil end,
}
function vm.run(code) assert(load(code, 'vm', 't', vm.env))() end
function vm.gfx() if vm.env[NAME] then vm.env[NAME].updateGFX(0.05) end end
function vm.loaded() return vm.env[NAME] ~= nil end

-- ---------------------------------------------------------------------------
-- 1. The car
-- ---------------------------------------------------------------------------
local function says(a, b, c, d)
  vm.said = {}
  ground(a, b, c, d)
  vm.gfx()
  local last = vm.said[#vm.said]
  return last and last:match('onTrackLimits%(7,(%w+)%)') or 'nothing'
end
vm.env.extensions.load(NAME)
check(vm.said[1] and vm.said[1]:find('onTrackLimits(7,nil)', 1, true) ~= nil,
  'loaded: it answers, and does not know yet')
check(says(TARMAC) == 'false', 'on the tarmac: on the track')
check(says(TARMAC) == 'nothing', 'and it says so once')
check(says(GRASS, GRASS, CURB, CURB) == 'nothing', 'two tires over the curb, two on it: still on')
check(says(GRASS, GRASS, GRASS, CURB) == 'nothing', 'one tire on the curb is enough')
check(says(GRASS) == 'true', 'all four on the grass: off')
check(says(DIRT, GRASS, 19, 16) == 'nothing', 'any loose ground is the same time off')
check(says(AIR) == 'nothing', 'in the air the last answer holds')
check(says(AIR, AIR, AIR, GRASS) == 'nothing', 'and with one tire down')
check(says(SANDY_ROAD) == 'false', 'a sandy road is a road')
check(says(AIR) == 'nothing' and says(AIR, AIR, AIR, GRASS) == 'nothing',
  'a jump off the track is not off it until half the tires are down')
check(says(AIR, AIR, GRASS, GRASS) == 'true', 'then it is')
check(says({ RUBBER, TARMAC }) == 'false', 'the tire\'s own rubber first: the ground is the other number')
check(says({ RUBBER, GRASS }) == 'true', 'whatever it is')
check(says({ RUBBER, RUBBER }) == 'nothing', 'rubber twice says nothing about the ground')
check(says(TARMAC) == 'false', 'back on')
vm.wheels.wheels[0].isBroken = true
check(says(TARMAC, GRASS, GRASS, GRASS) == 'true', 'a wheel lying on the track does not keep the car on it')
vm.wheels.wheels[0].isBroken = false
vm.env.extensions.unload(NAME)

-- ===========================================================================
-- 2. The client
-- ===========================================================================
local car = dofile('tests/lib/client.lua')
local H, veh, RM = car.handlers, car.veh, car.RM
raceManager = RM
local speed = 40
function veh:getVelocity() return { x = 0, y = speed, z = 0 } end
function veh:queueLuaCommand(code) if code:find(NAME, 1, true) then vm.run(code) end end
getObjectByID = function (id) return id == 7 and veh or nil end

-- A frame of the game, then of the car, then what the car said.
local function frames(n)
  for _ = 1, n or 1 do
    car.frame()
    vm.said = {}
    vm.gfx()
    for _, code in ipairs(vm.said) do load(code)() end
  end
end
local function secs(s) frames(math.floor(s / 0.05 + 0.5)) end
local function to(y, x) veh.x, veh.y = x or 0, y; frames() end
local function count(event)
  local n, last = 0, nil
  for i, s in ipairs(car.sent) do if s.event == event then n, last = n + 1, { at = i, p = s.payload } end end
  return n, last
end
local function notice(text)
  for _, h in ipairs(car.hooks) do
    if h.event == 'RaceManagerNotice' and (h.payload.msg or ''):find(text, 1, true) then return h.payload end
  end
end
local function clear() car.sent, car.hooks = {}, {} end
-- What the log says of the times off that did not count.
local logged = {}
log = function (_, _, text) if text:find('Let off', 1, true) then logged[#logged + 1] = text end end
local function letOff(why)
  local all = table.concat(logged, ' / ')
  local ok = #logged == 1 and all:find('(' .. why .. ')', 1, true) ~= nil
  logged = {}
  check(ok, 'the log says why, once: ' .. why .. ' (' .. all .. ')')
end

local function layout(stage)
  local function gate(y, x, hy) return { x = x or 0, y = y, z = 0, hx = 0, hy = hy or 1 } end
  H.RM_ApplyLayout({ name = 'oval', width = 40, height = 10, depth = 2, pointToPoint = stage,
    checkpoints = { gate(100), gate(200), gate(300), gate(400) },
    joker = { gate(120, 100), gate(180, 100) },
    pits = { { x = 200, y = 150, z = 0, hx = 0, hy = 1, width = 4, length = 8 } },
    pitEntry = { gate(120, 200) }, pitExit = { gate(180, 200) } })
end
local ON = { enabled = true, warnings = 3, keep = 85 }
local function state(more)
  local t = { phase = 'racing', totalLaps = 9, maxResets = -1, flag = 'green', drivers = { { id = 1, status = 'racing' } },
    trackLimits = ON }
  for k, v in pairs(more or {}) do t[k] = v end
  car.serverState(t)
end
-- What the Lights app was last told, and the last time it was told of a time off.
local function light()
  local last, flag
  for _, h in ipairs(car.hooks) do
    if h.event == 'RaceManagerLights' then
      last = h.payload
      if last.moment == 'limits' then flag = last end
    end
  end
  return last and last.light, flag
end
-- A session from its start, on the track, with the car's answer in.
local function session(more, stage)
  ground(TARMAC)
  speed = 40
  H.RM_ReleaseSpectate({ source = 'race' })
  state({ phase = 'waiting' })
  layout(stage)
  veh.x, veh.y = 0, 10
  state(more)
  secs(1.5)
  clear()
  logged = {}
end
-- Off the track for `s` seconds, leaving at `from` m/s and back at `at`.
local function off(s, from, at)
  speed = from or 40
  ground(GRASS); secs(s)
  speed = at or speed
  ground(TARMAC); secs(0.5)
end

-- The rule off.
session({ trackLimits = { enabled = false, warnings = 3, keep = 85 } })
check(not vm.loaded(), 'rule off: nothing is put in the car')
off(1)
check(count('RM_TrackLimit') == 0, 'and nothing is reported')
session({ trackLimits = false })
check(not vm.loaded(), 'a server that has no such rule is the same')

-- An offence.
session()
check(vm.loaded(), 'rule on: our car carries the extension')
off(1)
local n, last = count('RM_TrackLimit')
check(n == 1, 'one second off at full speed is reported once')
check(#logged == 0, 'and is not logged as let off')
check(last and last.p.lap == 1 and last.p.kept == 100 and math.abs(last.p.seconds - 1) < 0.11,
  'with the lap, the time off and the speed kept')
local lit, flag = light()
check(lit == 'cutLap' and flag == nil, 'the lights say the lap sets no time, and wait for the ruling')
state({ drivers = { { id = 1, status = 'racing', limitWarn = 1, limitHits = 1 } } })
lit, flag = light()
check(flag and flag.limits.warn == 1 and flag.limits.of == 3, 'then fly the flag with it')
to(110); to(210); to(310)
secs(3)
to(410)
n, last = count('RM_Lap')
check(n == 1 and last.p.cut == true, 'and the lap goes in as cut')
check(light() == 'off', 'over the line the lights are out')

-- What is not.
session()
off(0.15)
check(count('RM_TrackLimit') == 0, 'a hop of 0.15 s is let off')
letOff('under 0.2 s')
ground(GRASS); secs(0.15); ground(TARMAC); secs(0.1); ground(GRASS); secs(0.15); ground(TARMAC); secs(0.5)
check(count('RM_TrackLimit') == 1, 'two of them 0.1 s apart are one time off')
clear()
off(0.5); off(0.5)
check(count('RM_TrackLimit') == 2, 'and two half a second apart are two')
clear()
off(2, 40, 30)
check(count('RM_TrackLimit') == 0, 'coming back with 75% of the speed is a mistake that cost time')
check((logged[1] or ''):find('left at 144 km/h, 75% of the speed kept', 1, true) ~= nil, 'with the speeds in the log')
letOff('kept less than 85%')
off(2, 40, 34)
check(count('RM_TrackLimit') == 1, '85% counts')
clear()
off(2, 9, 25)
check(count('RM_TrackLimit') == 0, 'a car creeping off after a spin, and back on faster, is not one')
letOff('left at under 36 km/h')
off(11)
check(count('RM_TrackLimit') == 0, 'eleven seconds off is the track')
letOff('over 10 s')
ground(GRASS); secs(0.5); to(110); to(210); secs(0.5); ground(TARMAC); secs(0.5)
check(count('RM_TrackLimit') == 0, 'and so is ground with two gates on it')
letOff('2 gates passed')
RM.onTrackLimits(99, true); secs(1); RM.onTrackLimits(99, false); secs(0.5)
check(count('RM_TrackLimit') == 0, 'another car\'s answer is nothing to us')

-- Speed kept at 0: every one.
session({ trackLimits = { enabled = true, warnings = 3, keep = 0 } })
off(1, 40, 2)
check(count('RM_TrackLimit') == 1, 'speed kept 0 counts a spin too')

-- Over the line.
session()
to(110); to(210); to(310); secs(3)
ground(GRASS); secs(0.5)
to(410); secs(0.5)
ground(TARMAC); secs(0.5)
n, last = count('RM_TrackLimit')
local laps, lap = count('RM_Lap')
check(n == 1 and laps == 1 and last.at < lap.at and last.p.lap == 1,
  'off across the line: reported once, for the lap it began on, before that lap')
check(lap.p.cut == true, 'which is cut')
check(#logged == 0, 'the rest of it is not logged as let off')
to(410, 600); to(10, 600); to(10); to(110); to(210); to(310); secs(3); to(410)
laps, lap = count('RM_Lap')
check(laps == 2 and lap.p.cut == nil, 'and the next one is clean')

-- Where it does not run.
session()
ground(GRASS); secs(0.5)
RM.onVehicleResetted(7)
secs(0.1); ground(TARMAC); secs(1)
check(count('RM_TrackLimit') == 0, 'a reset ends the time off')
letOff('a reset')
off(1)
check(count('RM_TrackLimit') == 1, 'and the car is watched again after it')

vm.env.extensions.unload(NAME)
RM.onVehicleResetted(7)
secs(1.5)
check(vm.loaded(), 'a reload that dropped the extension gets it back')

session()
ground(GRASS); secs(0.5)
state({ caution = true, flag = 'yellow' }); secs(0.5)
state(); ground(TARMAC); secs(0.5)
check(count('RM_TrackLimit') == 0, 'a caution while off lets it go')
for what, more in pairs({ ['under caution'] = { caution = true, flag = 'yellow' },
  ['with a caution called'] = { cautionPending = true, flag = 'yellow' },
  ['on the pace lap'] = { pacing = true }, ['under red'] = { flag = 'red' },
  ['under a yellow'] = { flag = 'yellow' } }) do
  session(); state(more); off(1)
  check(count('RM_TrackLimit') == 0, 'nothing counts ' .. what)
  letOff('not under green')
end

session()
to(110, 200); to(130, 200); secs(0.2); off(1)
check(count('RM_TrackLimit') == 0, 'nor in the pit lane')
letOff('the pit lane')
to(170, 200); to(190, 200); secs(0.2); off(1)
check(count('RM_TrackLimit') == 1, 'it does past the exit')

session({ jokerEnabled = true, jokerLap1 = true })
to(110, 100); to(130, 100); off(1)
check(count('RM_TrackLimit') == 0, 'nor on the joker route')
letOff('the joker route')
to(170, 100); to(190, 100); off(1)
check(count('RM_TrackLimit') == 1, 'it does once that is done')

session({ phase = 'qualifying', qualiOutLap = true, drivers = { { id = 1, status = 'qualifying' } } })
off(1)
check(count('RM_TrackLimit') == 0, 'nor on qualifying\'s out lap')
letOff('an out lap')
to(110); to(210); to(310); secs(3); to(410); clear()
off(1)
check(count('RM_TrackLimit') == 1, 'it does on a timed one')
lit, flag = light()
check(lit == 'cutLap' and flag and flag.limits.lap == 1 and flag.limits.warn == nil,
  'and the lights say which timed lap has no time')

-- A sprint stage: one run, which keeps its time in a race.
session({}, true)
off(1)
check(count('RM_TrackLimit') == 1 and light() ~= 'cutLap', 'a stage: reported, and not said to have no time')

-- Practice: told, never sent, and no practice time.
session({ phase = 'waiting', drivers = {} })
off(1)
check(#logged == 0, 'with no session on, driving on the grass is not logged')
H.RM_Practice({ on = true, layout = 'oval' })
veh.x, veh.y = 0, 10
secs(3)
local function practiceLap(cut)
  to(410, 600); to(10, 600); to(10)
  clear()
  if cut then off(1) end
  to(110); to(210); to(310); secs(3); to(410); secs(0.2)
end
practiceLap(false)
check(count('RM_PracticeLap') == 1, 'a clean practice lap goes to the practice board')
practiceLap(true)
check(notice('TRACK LIMITS') ~= nil and count('RM_TrackLimit') == 0, 'practice: the driver is told and nobody else')
lit, flag = light()
check(flag ~= nil and flag.limits.lap == nil and lit == 'off', 'on the lights too, until the line')
check(count('RM_PracticeLap') == 0, 'and the lap sets no practice time')
practiceLap(false)
check(count('RM_PracticeLap') == 1, 'the next one does')
to(410, 600); to(10, 600); to(10)
off(1)
H.RM_Practice({ on = false }); secs(0.5)
H.RM_Practice({ on = true, layout = 'oval' })
veh.x, veh.y = 0, 10
secs(3)
practiceLap(false)
check(count('RM_PracticeLap') == 1, 'a cut in the run before does not count against a new one')
H.RM_Practice({ on = false })

-- The row: a lift that track limits gave is not a skipped checkpoint.
local LIFT = { enabled = false, warnings = 0, type = 'lift', penaltySec = 5, liftSec = 3, liftWindow = 30 }
local function row(more)
  local me = { id = 1, status = 'racing' }
  for k, v in pairs(more) do me[k] = v end
  return { drivers = { me }, cpSkip = LIFT }
end
session(row({}))
state(row({ limitWarn = 1, limitHits = 2, liftOwed = 1, liftWindowLeft = 30 }))
check(notice('Checkpoint skipped') == nil, 'a lift from track limits is not announced as a skip')
state(row({ limitWarn = 1, limitHits = 2, liftOwed = 2, liftWindowLeft = 30 }))
check(notice('Checkpoint skipped') ~= nil, 'one from a skip still is')
local up
for _, h in ipairs(car.hooks) do if h.event == 'RaceManagerUpdate' then up = h.payload end end
check(up and up.myCpSkip and up.myCpSkip.limitWarn == 1, 'the panel is given our own warnings')

-- Off again.
state({ trackLimits = { enabled = false, warnings = 3, keep = 85 } })
check(not vm.loaded(), 'the rule switched off takes the extension out')
state(); secs(1.5)
check(vm.loaded(), 'and on puts it back')
RM.onExtensionUnloaded()
check(not vm.loaded(), 'the mod unloading takes it out too')

-- ===========================================================================
-- 3. The server
-- ===========================================================================
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Alice', [2] = 'Bob' })
local registered = {}
MP.RegisterEvent = function (event, fn) registered[event] = fn end
print = function () end
S.boot()
check(registered.RM_TrackLimit == 'RM_onTrackLimit' and registered.RM_SetTrackLimits == 'RM_onSetTrackLimits',
  'both events are registered')
local function now() return S.last('RM_Update') end
local function driver(pid)
  for _, d in ipairs(now().drivers) do if d.id == pid then return d end end
end
local function told(pid, text)
  for _, e in ipairs(S.sent) do
    if e.target == pid and e.event == 'RM_Notice' and e.payload.msg:find(text, 1, true) then return e.payload.msg end
  end
end
local function chat(pid, text)
  for _, c in ipairs(S.chat) do if c.to == pid and c.msg:find(text, 1, true) then return c.msg end end
end
local function forget() S.chat = {}; S.sent = { { target = -1, event = 'RM_Update', payload = now() } } end
local function tick(s) for _ = 1, math.floor(s * 10 + 0.5) do RM_Tick() end end
local function limit(pid, lapNo, seconds, kept)
  RM_onTrackLimit(pid, string.format('{"lap":%s,"seconds":%s,"kept":%s}', lapNo, seconds or 1.2, kept or 97))
end
local function runLap(pid, t, cut)
  RM_onLap(pid, string.format('{"lapTime":%.3f%s}', t or 60, cut and ',"cut":true' or ''))
end
local function go(phase)
  if phase == 'qualifying' then RM_onStartQualifying(0) else RM_onGenerateGrid(0) end
  RM_onStartCountdown(0)
  for _ = 1, 70 do
    if now().phase == (phase or 'racing') then break end
    RM_CountdownTick()
  end
  check(now().phase == (phase or 'racing'), 'the ' .. (phase or 'race') .. ' is running')
end
local function stop()
  RM_onEndRace(0)
  if now().phase ~= 'waiting' and now().phase ~= 'finished' then RM_onEndRace(0) end
end

RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')
for pid = 0, 2 do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":5}')

-- The rule, as shipped and as set.
local tl = now().trackLimits
check(tl and tl.enabled == false and tl.warnings == 3 and tl.keep == 65, 'as shipped: off, 3 warnings, 65%')
RM_onSetTrackLimits(1, '{"enabled":true}')
check(now().trackLimits.enabled == false, 'a driver cannot switch it on')
RM_onSetTrackLimits(0, '{"enabled":true,"warnings":500,"keep":-20}')
tl = now().trackLimits
check(tl.enabled == true and tl.warnings == 99 and tl.keep == 0, 'race control can, and its numbers are clamped')
RM_onSetTrackLimits(0, '{"warnings":2.7,"keep":85}')
tl = now().trackLimits
check(tl.enabled == true and tl.warnings == 2 and tl.keep == 85, 'a field left out keeps its value')
RM_onSetTrackLimits(0, 'not json'); RM_onSetTrackLimits(0, '{"warnings":"many"}')
check(now().trackLimits.warnings == 2, 'and nonsense changes nothing')
check(now().cpSkip.enabled == false, 'checkpoint skips are off all along')

-- Warnings, then time.
go()
RM_onSetTrackLimits(0, '{"enabled":false}')
check(now().trackLimits.enabled == true, 'locked while a session runs')
forget()
limit(1, 1)
local d = driver(1)
check(d.limitWarn == 1 and d.limitHits == 1 and d.penaltySeconds == nil, 'the first time: warning 1/2')
check(told(1, 'TRACK LIMITS: warning 1/2') ~= nil, 'the driver is told')
check(chat(0, 'Alice off the track on lap 1 (1.2s, kept 97% of their speed): warning 1/2') ~= nil,
  'and race control who, where and how much')
limit(1, 1)
check(driver(1).limitHits == 1, 'a second report at the same moment is not a second offence')
tick(1.5)
for what, bad in pairs({ ['another lap'] = { 2 }, ['no time'] = { 1, 0 }, ['a time too long'] = { 1, 99 },
  ['less speed than the rule'] = { 1, 1, 84 }, ['a speed no car has'] = { 1, 1, 5000 },
  ['words'] = { '"one"' }, ['a lap and a half'] = { 1.5 } }) do
  limit(1, bad[1], bad[2], bad[3])
  check(driver(1).limitHits == 1, what .. ' is refused')
end
RM_onTrackLimit(1, ''); RM_onTrackLimit(1, '{'); RM_onTrackLimit(1, '[]'); RM_onTrackLimit(9, '{"lap":1,"seconds":1,"kept":90}')
check(driver(1).limitHits == 1, 'and so is what is no report')
limit(1, 1)
check(told(1, 'TRACK LIMITS: last warning (2/2), next time: +5.0s') ~= nil, 'the last warning says what comes next')
forget()
tick(1.5); limit(1, 1)
d = driver(1)
check(d.limitWarn == 2 and d.limitHits == 3 and d.penaltySeconds == 5, 'then the penalty, with checkpoint skips off')
check(d.cutPen == nil and d.checkpointWarningsUsed == nil, 'none of it counted as a skip')
check(told(1, 'TRACK LIMITS: +5.0s penalty (warnings used up)') ~= nil, 'the driver is told')
check(chat(0, 'Alice off the track on lap 1 (1.2s, kept 97% of their speed): +5.0s') ~= nil, 'and race control')

-- The lap.
runLap(1, 50); runLap(2, 61)
runLap(1, 50); runLap(2, 61)
check(driver(1).raceBest == 50, 'a clean lap is timed')
tick(1.5); limit(1, 3)
runLap(1, 40)
check(driver(1).raceBest == 50 and driver(1).currentLap == 4, 'one with a time off counts and sets no time')
runLap(2, 41, true)
check(driver(2).raceBest == 61, 'so does one its client says was cut')

-- Under green only.
local hits = driver(1).limitHits
RM_onSetFlag(0, '{"flag":"yellow"}')
tick(1.5); limit(1, 4)
check(driver(1).limitHits == hits, 'nothing counts under a yellow')
RM_onSetFlag(0, '{"flag":"green"}')
RM_onCaution(0)
check(now().cautionPending == true or now().caution == true, 'a caution is called')
tick(1.5); limit(1, 4)
check(driver(1).limitHits == hits, 'nor with a caution out')
RM_onSetResultsSave(0, '{"admins":true}')
RM_onSteward(0, '{"pid":1,"action":"time","seconds":2}')
stop()
local text = (S.last('RM_ResultsFile') or {}).text or ''
check(text:find(' Track limits: 2 warnings, then +5.0s each time off the track with 85% of the speed kept', 1, true) ~= nil,
  'the results state the rule')
check(text:find(' Checkpoint skips:', 1, true) == nil, 'and not the one that was off')
local line = text:match('\n(%w+ [^\n]*Alice[^\n]*W 2/2[^\n]*)') or ''
check(line:find('4 off track (W 2/2, +10.0s), +12.0s, 2 cut laps', 1, true) ~= nil,
  'the Track cuts cell has them, apart from race control\'s 2 s (' .. line .. ')')
RM_onSetResultsSave(0, '{"admins":false}')

-- A lift, served or not, with checkpoint skips off.
RM_onSetTrackLimits(0, '{"warnings":0}')
RM_onSetCheckpointSkip(0, '{"enabled":false,"type":"lift","penaltySec":5,"liftSec":3,"liftWindow":10}')
go()
check(driver(1).limitHits == nil and driver(1).limitWarn == nil, 'GO starts everyone clean')
forget()
limit(1, 1); limit(2, 1)
check(driver(1).liftOwed == 1 and driver(1).penaltySeconds == nil, 'no warnings: a lift is owed at once')
check(told(1, 'TRACK LIMITS: LIFT OFF THE THROTTLE for 3.0s within 10s') ~= nil, 'and the driver told to lift')
tick(4)
RM_onLiftServed(1, '{"lap":1}')
check(driver(1).liftOwed == nil and driver(1).penaltySeconds == nil, 'served, it costs nothing more')
tick(7)
check(driver(2).liftOwed == nil and driver(2).penaltySeconds == 5, 'not served, it becomes time')
stop()

-- Qualifying.
go('qualifying')
runLap(1, 70)
forget()
limit(1, 2)
check(told(1, 'TRACK LIMITS: this lap will not be timed') ~= nil, 'qualifying: the driver is told')
check(driver(1).limitHits == nil and driver(1).liftOwed == nil, 'and there is no penalty')
runLap(1, 55)
check(driver(1).qualiBest == nil and chat(1, 'Lap not timed: you left the track on it.') ~= nil, 'the lap is not timed')
check(driver(1).qualiLaps == 1 and driver(1).qualiCutLaps == 1 and driver(2).qualiCutLaps == nil,
  'the board is told it was completed, and cut')
runLap(1, 58)
check(driver(1).qualiBest == 58, 'the next one is')
stop()

-- Off.
RM_onSetTrackLimits(0, '{"enabled":false}')
go()
limit(1, 1)
check(driver(1).limitHits == nil and driver(1).liftOwed == nil, 'rule off: a report does nothing')
runLap(1, 60); runLap(1, 47, true)
check(driver(1).raceBest == 47, 'and a cut flag changes no lap')
stop()

print = say
done()
