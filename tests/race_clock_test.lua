-- Headless test for THE CLOCK OF A SESSION (server/RaceManager/clock.lua): real
-- time, whenever the ticks come.
--
-- BeamMP fires a 100 ms timer about every 110 ms. RM_Tick counted 0.1 s a tick,
-- so every clock on the server ran about 9% slow. Here the ticks come as late
-- as BeamMP's do, against a fake MP.CreateTimer:
--   * a race time, a timed race, timed qualifying and its grace, and a red flag
--     all come out in real seconds
--   * nothing from before the start is in them
--   * a stalled server is given 2 seconds at most, and costs no honest lap
--   * a derby and a drag pass keep time the same way
--   * with no timer, or a broken one, a tick is the fixed step it always was
--
-- Run from the repo root: lua tests/race_clock_test.lua

local check, done = dofile('tests/lib/check.lua')('race_clock_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Ann', [2] = 'Ben' })
print = function () end

local TICK = 0.11      -- what BeamMP makes of 100 ms
local now = 5000       -- the real clock, in seconds
local due = now + TICK
local timers = {}      -- [name] = how many are running

MP.CreateTimer = function ()
  local from = now
  return { GetCurrent = function (self) assert(self); return now - from end }
end
MP.SendChatMessage = function (_, msg) S.chat[#S.chat + 1] = { at = now, msg = msg } end
MP.CreateEventTimer = function (name) timers[name] = (timers[name] or 0) + 1 end
MP.CancelEventTimer = function (name) timers[name] = 0 end

S.boot()
local race = require('discord').host.race
for pid = 0, 2 do RM_onPlayerJoin(pid) end
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')

-- Real seconds go by, with the server ticking late all through them.
local function wait(seconds)
  local till = now + seconds
  while due <= till do
    now, due = due, due + TICK
    RM_Tick()
  end
  now = till
end
-- The server does nothing for a while, then ticks.
local function stall(seconds)
  now = now + seconds
  due = now + TICK
  RM_Tick()
end
local function go()
  S.chat = {}
  RM_onStartCountdown(0)
  for _ = 1, 3 do wait(1.03); RM_CountdownTick() end
  RM_onRetire(0)                   -- the admin does not drive
  return now
end
-- What a tick and a half can be out by: a clock moves on ticks only.
local function near(got, want, off)
  return type(got) == 'number' and math.abs(got - want) <= (off or 0.17)
end
local function lap(pid, t) RM_onLap(pid, '{"lapTime":' .. t .. '}') end
local function row(name)
  for _, d in pairs(S.last('RM_Update').drivers) do if d.name == name then return d end end
  return {}
end
local function said(needle)
  for _, c in ipairs(S.chat) do if c.msg:find(needle, 1, true) then return c.at end end
end
local function flag(f) RM_onSetFlag(0, '{"flag":"' .. f .. '"}') end
local function limits(json) RM_onSetRaceLimits(0, json) end

-- ---------------------------------------------------------------------------
-- 1. A race time
-- ---------------------------------------------------------------------------
wait(300)
check(race.time == 0, 'no session, no clock')
limits('{"mode":"laps","laps":2}')
RM_onGenerateGrid(0)
wait(40)
local start = go()
check(race.time == 0, 'the clock starts at GO, with nothing from before it')
wait(0.5)
check(near(race.time, 0.5), 'nor on the first ticks')
wait(49.5); lap(1, 50)
wait(3);    lap(2, 53)
check(near(race.time, now - start), 'the clock follows real time')
check(near(row('Ben').gap, 3), 'so does a gap')
wait(54.8); lap(1, 57.8)
check(near(row('Ann').finishTime, 107.8), 'a race time is the laps it is made of')
check(row('Ann').lastLap == 57.8, 'and the last of them stands')

-- The hold at the flag, in real seconds.
wait(2); lap(2, 56.8)
check(near(row('Ben').finishTime, 109.8), 'and so is the next one home')
local home = now
wait(4.8)
check(race.phase == 'racing', 'the results are held for their five seconds')
wait(0.4)
check(race.phase == 'finished' and near(now, home + 5, 0.3), 'and no longer')

-- ---------------------------------------------------------------------------
-- 2. A red flag: its time comes out of the race, all of it and no more
-- ---------------------------------------------------------------------------
limits('{"mode":"laps","laps":1}')
RM_onGenerateGrid(0)
go()
wait(30); flag('red')
wait(45); flag('green')
wait(20); lap(1, 50)
check(near(row('Ann').finishTime, 50, 0.3), 'a red flag of 45 seconds is not in the race time')
check(near(race.time, 95), 'and is on the session clock')
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 3. A timed race
-- ---------------------------------------------------------------------------
limits('{"mode":"timed","seconds":120}')
RM_onGenerateGrid(0)
start = go()
wait(119.8)
check(not race.raceExpired, 'a two minute race is not over early')
wait(0.4)
check(race.raceExpired and near(said('TIME UP'), start + 120), 'and time is up at two minutes')
-- Nobody takes the line: the grace is real seconds too, twice over.
wait(179.5)
check(not race.finalLap, 'the wait for the leader is three minutes')
wait(0.7)
check(race.finalLap, 'and then the flag is out')
RM_onEndRace(0)

RM_onGenerateGrid(0)
start = go()
wait(60); flag('red'); wait(30); flag('green'); wait(59.5)
check(not race.raceExpired, 'a red flag stops a timed race')
wait(1)
check(race.raceExpired and near(said('TIME UP'), start + 150, 0.4), 'for as long as it is out')
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 4. Timed qualifying, its grace, and a lap held to the server's clock
-- ---------------------------------------------------------------------------
RM_onSetQualiLimits(0, '{"laps":0,"seconds":300}')
RM_onStartQualifying(0)
start = go()
wait(30); lap(1, 30)               -- the out lap
wait(90); lap(1, 84)
check(row('Ann').qualiBest == nil, 'six seconds quicker than the lap took is not a time')
wait(90); lap(1, 85.5)
check(row('Ann').qualiBest == 85.5, 'inside the slack it is')
flag('red'); wait(60); flag('green')
check(near(race.qualiTime, 210, 0.3), 'a red flag stops the clock of qualifying')
wait(89.5)
check(not race.finalLap, 'five minutes of qualifying is not over early')
wait(1)
check(race.finalLap and near(race.qualiTime, 300), 'and ends at five minutes')
check(near(S.last('RM_Update').finalLapLeft, 180, 1), 'with three for the lap they are on')
wait(178)
check(race.phase == 'qualifying', 'all three of them')
wait(3)
check(race.phase == 'waiting' and said('the final-lap grace expired'), 'and no more')
RM_onSetQualiLimits(0, '{"laps":0,"seconds":0}')

-- ---------------------------------------------------------------------------
-- 5. A server that stalls
-- ---------------------------------------------------------------------------
RM_onStartQualifying(0)
go()
wait(30); lap(1, 30)
local before = race.time
stall(1.5)
check(near(race.time - before, 1.5), 'a short stall is time like any other')
before = race.time
stall(60)
check(near(race.time - before, 2), 'a long one counts for two seconds')
wait(20); lap(1, 81)
-- The worst two stalls can do to one lap: it begins as the first one ends, heard
-- before the tick that counts it, and ends as the second begins, heard after.
now = now + 8; lap(1, 90); stall(0)
wait(82)
stall(8); lap(1, 82)
check(row('Ann').lastLap == 82 and not said('Lap not timed'), 'an honest lap between two stalls stands')
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 6. Without a timer to go by
-- ---------------------------------------------------------------------------
local clock = require('clock')
local c = clock.new(250)
check(c.step() == 0.25, 'a clock nobody started takes the fixed step')

local reading = 10
MP.CreateTimer = function () return { GetCurrent = function () return reading end } end
c.start()
reading = 10.4
check(near(c.step(), 0.4, 1e-9), 'the step is what went by')
reading = 3
check(c.step() == 0.25, 'a clock set back does not take time off')
reading = 3.3
check(near(c.step(), 0.3, 1e-9), 'and is followed from there')
check(c.step() == 0.25, 'one that has stopped does not stop the race')
reading = 'soon'
check(c.step() == 0.25, 'nor does a reading that is no number')
reading = 9
check(c.step() == 0.25, 'and what went by meanwhile is not added after it')

for _, how in ipairs({ 'none', 'broken' }) do
  MP.CreateTimer = how == 'broken' and function () error('no timers here') end or nil
  limits('{"mode":"laps","laps":1}')
  RM_onGenerateGrid(0)
  go()
  for _ = 1, 100 do RM_Tick() end
  check(near(race.time, 10, 1e-6), 'a server with no timer counts 0.1 s a tick (' .. how .. ')')
  RM_onEndRace(0)
end

-- ---------------------------------------------------------------------------
-- 7. A derby
-- ---------------------------------------------------------------------------
MP.CreateTimer = function ()
  local from = now
  return { GetCurrent = function () return now - from end }
end
RM_onResetLeaderboard(0)
RM_onDerbySetShape(0, '{"cx":0,"cy":0,"cz":0,"halfW":50,"halfL":50,"rot":0}')
RM_onDerbyFormUp(0)
RM_onDerbyStart(0)
for _ = 1, 3 do now = now + 1.03; RM_DerbyCountdownTick() end
local derby = function () return S.last('RM_DerbyUpdate') end
check(derby().derbyPhase == 'running', 'a derby is running')
for _ = 1, 100 do now = now + 1.06; RM_DerbyTick() end
check(near(derby().derbyTime, 106, 0.01), 'a derby is timed in real seconds')

-- ---------------------------------------------------------------------------
-- 8. A drag pass
-- ---------------------------------------------------------------------------
RM_onDerbyEnd(0); RM_onDerbyEnd(0)
local starts, gates = {}, {}
for i = 1, 4 do starts[i] = string.format('{"x":0,"y":%d,"z":0,"hx":0,"hy":1}', i * 4) end
for i = 1, 2 do gates[i] = string.format('{"x":%d,"y":0,"z":0,"hx":0,"hy":1}', i * 400) end
RM_onSaveLayout(0, '{"name":"Strip","width":20,"height":8,"depth":2,"pointToPoint":true,"confirmDrop":true,'
  .. '"checkpoints":[' .. table.concat(gates, ',') .. '],"startPositions":[' .. table.concat(starts, ',') .. ']}')
RM_onLoadLayout(0, '{"name":"Strip"}')

local function drag(key)
  for i = #S.sent, 1, -1 do
    local e = S.sent[i]
    if e.event == 'RM_DragUpdate' and e.payload[key] ~= nil then return e.payload[key] end
  end
end
local function dragTicks(seconds)
  for _ = 1, math.floor(seconds / 0.275 + 0.5) do now = now + 0.275; RM_DragTick() end
end
RM_onDragSetConfig(0, '{"format":"single","lanes":2,"advance":1,"seed":"order","holdResult":5,'
  .. '"timeout":60,"stageMode":"rollup","autoStart":true,"stageWait":20}')
RM_onDragBuild(0, '')
RM_onDragStage(0)
check(drag('dragPhase') == 'staging' and timers.RM_DragTick == 1, 'a roll-up pass ticks from staging')
dragTicks(19)
check(drag('dragPhase') == 'staging', 'the wait for the field is not cut short')
dragTicks(1.5)
check(drag('dragPhase') == 'tree', 'and is twenty seconds')
check(timers.RM_DragTick == 1, 'the tree does not start a second timer beside the first')
local green = now
while drag('dragPhase') == 'tree' and now < green + 10 do dragTicks(0.275) end
green = now
dragTicks(59)
check(drag('dragPhase') == 'running', 'a pass has its whole minute')
dragTicks(1.5)
check(drag('dragPhase') == 'result', 'and is timed out after it')
dragTicks(4.4)
check(drag('dragPhase') == 'result', 'the result stands')
dragTicks(1.1)
check(drag('dragPhase') ~= 'result', 'for five seconds')

done()
