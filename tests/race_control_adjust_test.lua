-- Headless test for RACE CONTROL'S LAP AND TIME PENALTY, in
-- server/RaceManager/main.lua (race.adjustDriverLaps, race.adjustPenalty).
--
-- Race control picks one driver and gives them a lap (one the free pass or laps
-- back did not hand over), takes one away, or adds or takes off seconds of time
-- penalty. Both ride RM_Steward, as the black flag does.
--
--   * A LAP UNDER GREEN is credited at once, and the client is told the lap it
--     now owns (RM_LapCredit): it stamps every progress report with it.
--   * A LAP UNDER A CAUTION is awarded as the free pass's is: the tail of its
--     new lap on the board, and owed until the car is there on the road. A lap
--     credited where the car stands would put a lapped car right behind the
--     leader in the lead by race distance at the green.
--   * TIME joins the car's penalty seconds, so the classification counts it.
--     Taken off, it is never below none.
--
-- Run from the repo root: lua5.3 tests/race_control_adjust_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local RULES_FILE = 'Resources/Server/PhoenixRM Server/Data/rules.json'
os.remove(RULES_FILE)

local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan' }
local lastState, chatLog = nil, {}
local resultsText = nil
local lapCredits, notices = {}, {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chatLog[#chatLog + 1] = { to = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' and target == -1 then lastState = payload end
    if event == 'RM_ResultsFile' then resultsText = payload.text end
    if event == 'RM_LapCredit' then lapCredits[target] = payload end
    if event == 'RM_Notice' then notices[target] = payload end
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  RemoveVehicle = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/gridmap_v2/info.json' end,
}
Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}

dofile('server/RaceManager/main.lua')

local function driver(pid)
  for _, d in ipairs(lastState.drivers) do
    if d.id == pid then return d end
  end
end
local function chatTo(pid, text)
  for _, c in ipairs(chatLog) do
    if c.to == pid and c.msg:find(text, 1, true) then return c.msg end
  end
end
local function chatHas(text)
  for _, c in ipairs(chatLog) do
    if c.msg:find(text, 1, true) then return c.msg end
  end
end
local function chatClear() chatLog = {} end
local function seconds(n)
  for _ = 1, math.floor(n * 10 + 0.5) do RM_Tick() end
end
local function lap(pid) RM_onLap(pid, '{"lapTime":60}') end
local function report(pid, lapNum, cp, dist)
  RM_onProgress(pid, string.format('{"lap":%d,"cp":%d,"dist":%.1f}', lapNum, cp, dist))
end
local function json(t)
  local parts = {}
  for k, v in pairs(t) do
    parts[#parts + 1] = string.format('"%s":%s', k,
      type(v) == 'string' and ('"' .. v .. '"') or tostring(v))
  end
  return '{' .. table.concat(parts, ',') .. '}'
end
local function steward(by, pid, action, extra)
  local t = { pid = pid, action = action }
  for k, v in pairs(extra or {}) do t[k] = v end
  RM_onSteward(by, json(t))
end
local function order()
  local out = {}
  for _, d in ipairs(lastState.drivers) do
    if not d.spectating then out[#out + 1] = d.id end
  end
  return table.concat(out, ',')
end
local function startRace()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  for _ = 1, 70 do
    if lastState.phase == 'racing' then break end
    RM_CountdownTick()
  end
end
local function endRace()
  RM_onEndRace(0)
  if lastState.phase ~= 'waiting' and lastState.phase ~= 'finished' then RM_onEndRace(0) end
end
local GATES = '[{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0},'
  .. '{"x":100,"y":100,"z":0,"hx":0,"hy":-1}]'

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":20}')
RM_onSetPaceLap(0, '{"enabled":false}')
RM_onSetFinishRule(0, '{"after":1,"seconds":600}')
RM_onSetResultsSave(0, '{"admins":true}')
RM_onSaveLayout(0, '{"name":"Adjust","width":20,"checkpoints":' .. GATES
  .. ',"pits":[{"x":-50,"y":0,"z":0,"hx":0,"hy":1}]}')
RM_onLoadLayout(0, '{"name":"Adjust"}')

-- ---------------------------------------------------------------------------
-- 1. Refused before a race, and by anyone not logged in
-- ---------------------------------------------------------------------------
chatClear()
steward(0, 3, 'lap', { laps = 1 })
check(chatTo(0, 'only while a race is running') ~= nil, 'no lap is given before a race')
steward(0, 3, 'time', { seconds = 5 })
check(chatTo(0, 'only while a race is running') ~= nil, 'nor a time penalty')
steward(0, 3, 'place', { pos = 1 })
check(chatTo(0, 'a car is placed only while a race is running') ~= nil, 'nor is a car placed')
steward(0, 3, 'dq')
check(chatTo(0, 'disqualified only while a race is running') ~= nil, 'nor a driver ruled out')
steward(0, 99, 'dq')
check(chatTo(0, 'that driver is not in this session') ~= nil, 'nor anyone who is not here')

startRace()
check(lastState.phase == 'racing', 'a race is running')

-- Alice and Bob on the lead lap, Cara one down, Dan two down.
lap(1); lap(2); lap(3); lap(4)
lap(1); lap(2); lap(3)
lap(1); lap(2)
check(driver(1).currentLap == 4 and driver(3).currentLap == 3 and driver(4).currentLap == 2,
  'Alice leads on lap 4, Cara is on lap 3, Dan on lap 2')

local before = driver(3).currentLap
steward(2, 3, 'lap', { laps = 1 })
check(driver(3).currentLap == before, 'a driver who is not logged in cannot give a lap')
steward(2, 3, 'time', { seconds = 5 })
check(driver(3).penaltySeconds == nil, 'nor a time penalty')

-- ---------------------------------------------------------------------------
-- 2. A lap under green: credited at once
-- ---------------------------------------------------------------------------
chatClear()
lapCredits = {}
steward(0, 3, 'lap', { laps = 1, reason = 'Free pass missed' })
check(driver(3).currentLap == 4, 'Cara is given her lap back: lap 4 (got '
  .. tostring(driver(3).currentLap) .. ')')
check(lapCredits[3] and lapCredits[3].lap == 4 and lapCredits[3].laps == 1
  and lapCredits[3].reason == 'racecontrol',
  'and her client is told the lap it now owns, as race control\'s')
check(chatTo(-1, 'Race control: Cara +1 lap (Free pass missed). Now on lap 4.') ~= nil,
  'the field is told, with the reason')
check(chatHas('Race control: Cara +1 lap (Free pass missed), now on lap 4, by Admin') ~= nil,
  'and race control, with who gave it')

-- She is on the lead lap now: her race distance places her.
report(1, 4, 1, 10.0)
report(2, 4, 1, 20.0)
report(3, 4, 1, 30.0)
report(4, 2, 1, 40.0)
seconds(0.5)
check(order() == '1,2,3,4', 'placed by the new race distance (got ' .. order() .. ')')
check(driver(3).down == nil or driver(3).down == 0, 'and no longer a lap down')

-- Taken away.
chatClear()
lapCredits = {}
steward(0, 4, 'lap', { laps = -1 })
check(driver(4).currentLap == 1, 'a lap is taken from Dan: lap 1')
check(lapCredits[4] and lapCredits[4].lap == 1 and lapCredits[4].laps == -1,
  'and his client is told')
check(chatTo(-1, 'Race control: Dan -1 lap. Now on lap 1.') ~= nil, 'the field is told')
chatClear()
steward(0, 4, 'lap', { laps = -1 })
check(driver(4).currentLap == 1 and chatTo(0, 'Dan is on lap 1') ~= nil,
  'never below lap 1, and race control is told why')
chatClear()
steward(0, 4, 'lap', { laps = 0 })
check(chatTo(0, 'give or take 1 to 10 laps') ~= nil, 'no lap is refused')
steward(0, 4, 'lap', { laps = 11 })
check(driver(4).currentLap == 1, 'and more than ten is refused')
steward(0, 4, 'lap', { laps = 1 })
check(driver(4).currentLap == 2, 'Dan has it back')

-- ---------------------------------------------------------------------------
-- 3. A lap under a caution: awarded at the tail, owed until there
-- ---------------------------------------------------------------------------
-- Bob racing back to the line: the caution is not official yet.
lap(1); lap(2); lap(3)
-- Alice 5, Bob 5, Cara 5, Dan 2: Dan three down.
chatClear()
RM_onCaution(0)
check(lastState.cautionPending == true, 'the caution is called, the field races back')
steward(0, 4, 'lap', { laps = 1 })
check(driver(4).currentLap == 2 and chatTo(0, 'racing back to the line') ~= nil,
  'no lap while the field is racing back to the line')
chatClear()
steward(0, 3, 'place', { pos = 1 })
check(chatTo(0, 'racing back to the line: wait') ~= nil, 'nor is a car placed')

lap(1)                          -- Alice: official
lap(2); lap(3)                  -- Bob, Cara lock on the lead lap
check(lastState.caution == true, 'the caution is official')
chatClear()
steward(0, 4, 'lap', { laps = 1 })
check(driver(4).currentLap == 2 and chatTo(0, 'has not locked its caution place yet') ~= nil,
  'a car still to lock its place is refused, and told why')
chatClear()
steward(0, 4, 'place', { pos = 1 })
check(chatTo(0, 'has not locked its caution place yet') ~= nil, 'nor can it be placed')
lap(4)                          -- Dan locks three down
check(driver(4).cautionDown == 3, 'Dan locks three laps down (got '
  .. tostring(driver(4).cautionDown) .. ')')

chatClear()
lapCredits = {}
steward(0, 4, 'lap', { laps = 1, reason = 'Missed wave by' })
check(driver(4).currentLap == 3, 'under caution the lap is NOT credited where he stands')
check(driver(4).lapsOwed == 1 and driver(4).cautionDown == 2,
  'it is owed, and the board has him a lap closer')
check(lapCredits[4] == nil, 'his client is told nothing yet')
check(chatTo(-1, 'Race control: Dan +1 lap (Missed wave by). It counts once') ~= nil,
  'the field is told, and on what condition')

-- Taking a lap is for green running.
chatClear()
steward(0, 3, 'lap', { laps = -1 })
check(chatTo(0, 'a lap is taken under green') ~= nil, 'no lap is taken under a caution')

-- Dan is behind the field on the road: at the tail, and credited.
report(1, driver(1).currentLap, 2, 0.6)
report(2, driver(2).currentLap, 1, 10.0)
report(3, driver(3).currentLap, 1, 20.0)
report(4, driver(4).currentLap, 1, 90.0)
seconds(2)
check(driver(4).lapsOwed == nil and driver(4).currentLap == 4,
  'at the tail, the lap is credited (got lap ' .. tostring(driver(4).currentLap) .. ')')
check(lapCredits[4] and lapCredits[4].lap == 4 and lapCredits[4].reason == 'racecontrol',
  'and his client is told the lap it now owns')
check(order() == '1,2,3,4', 'the board holds him at the tail (got ' .. order() .. ')')

-- ---------------------------------------------------------------------------
-- 3b. Race control places a car in the frozen order
-- ---------------------------------------------------------------------------
check(order() == '1,2,3,4', 'the frozen order is Alice, Bob, Cara, Dan (got ' .. order() .. ')')
chatClear()
steward(2, 3, 'place', { pos = 1 })
check(order() == '1,2,3,4', 'a driver who is not logged in cannot place a car')
steward(0, 3, 'place', { pos = 1, reason = 'Lost it in the wreck' })
check(order() == '3,1,2,4', 'Cara to P1: Alice and Bob shift down one (got ' .. order() .. ')')
check(chatTo(-1, 'Race control: Cara placed P1 for the restart (Lost it in the wreck)') ~= nil,
  'the field is told')
check(chatTo(3, 'RACE CONTROL: you restart P1') ~= nil, 'and Cara is told where she restarts')
check(chatHas('Race control: Cara moved P3 to P1 under caution (Lost it in the wreck), by Admin') ~= nil,
  'and race control, with where from')
steward(0, 3, 'place', { pos = 3 })
check(order() == '1,2,3,4', 'and back down to P3 (got ' .. order() .. ')')
chatClear()
steward(0, 3, 'place', { pos = 4 })
check(order() == '1,2,3,4' and chatTo(0, 'P4 is not on the same lap as Cara') ~= nil,
  'never onto another lap: that is a lap given or taken')
steward(0, 3, 'place', { pos = 3 })
check(chatTo(0, 'Cara is already P3') ~= nil, 'her own place is refused, and said')
steward(0, 3, 'place', { pos = 0 })
check(chatTo(0, 'give a place from P1') ~= nil, 'and P0')

-- A pass between the car placed and the cars it goes past is settled by it.
report(1, driver(1).currentLap, 2, 0.6)
report(2, driver(2).currentLap, 1, 10.0)
report(3, driver(3).currentLap, 2, 5.0)
seconds(1)
check(driver(3).ucPassed == 'Bob', 'Cara passes Bob under caution (got '
  .. tostring(driver(3).ucPassed) .. ')')
steward(0, 3, 'place', { pos = 2 })
seconds(0.5)
check(order() == '1,3,2,4' and driver(3).ucPassed == nil,
  'placed ahead of Bob, she owes him nothing: race control has ruled (got ' .. order() .. ')')

RM_onRestart(0)
RM_onSetFlag(0, '{"flag":"green"}')
check(lastState.caution == false and lastState.flag == 'green', 'the green falls')
chatClear()
steward(0, 3, 'place', { pos = 1 })
check(chatTo(0, 'a car is placed only under a caution') ~= nil, 'no place is moved under green')

-- ---------------------------------------------------------------------------
-- 4. A time penalty, added and taken off
-- ---------------------------------------------------------------------------
chatClear()
notices = {}
steward(0, 2, 'time', { seconds = 10, reason = 'Unsafe rejoin' })
check(driver(2).penaltySeconds == 10, 'Bob has 10 s on his race time')
check(driver(2).cutPen == nil, 'none of it a skip, for his game to announce as one')
check(chatTo(-1, 'TIME PENALTY for Bob: +10.0s (Unsafe rejoin)') ~= nil, 'the field is told')
check(notices[2] and notices[2].kind == 'penalty' and notices[2].msg:find('TIME PENALTY: +10.0s', 1, true),
  'and Bob gets the penalty notice')
check(chatHas('Race control: Bob +10.0s time penalty (Unsafe rejoin), 10.0s in all, by Admin') ~= nil,
  'and race control, with the total')

steward(0, 2, 'time', { seconds = 2.26 })
check(driver(2).penaltySeconds == 12.3, 'tenths: 2.26 s is 2.3 (got '
  .. tostring(driver(2).penaltySeconds) .. ')')
chatClear()
steward(0, 2, 'time', { seconds = -4.3 })
check(driver(2).penaltySeconds == 8, 'taken off: 8 s left (got ' .. tostring(driver(2).penaltySeconds) .. ')')
check(chatTo(-1, 'Time penalty taken off Bob: -4.3s') ~= nil, 'and the field is told')
chatClear()
steward(0, 2, 'time', { seconds = -100 })
check(driver(2).penaltySeconds == nil, 'never below none: a time bonus is no penalty')
check(chatHas('Race control: Bob -8.0s time penalty, none left') ~= nil,
  'only what was on comes off, and race control is told')
chatClear()
steward(0, 2, 'time', { seconds = -5 })
check(chatTo(0, 'Bob has no time penalty to take off') ~= nil, 'nothing on, nothing to take off')
steward(0, 2, 'time', { seconds = 0 })
check(chatTo(0, 'add or remove 0.1 to 600 seconds') ~= nil, 'no seconds is refused')
steward(0, 2, 'time', { seconds = 601 })
check(driver(2).penaltySeconds == nil, 'and more than 600')
steward(0, 0, 'time', { seconds = 5 })
check(chatTo(0, 'is not racing or home') ~= nil, 'and a spectator')

-- It joins the other penalty seconds: a checkpoint skip's, served in the pits.
endRace()
RM_onResetLeaderboard(0)
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetCheckpointSkip(0, '{"enabled":true,"pitServe":"required","pitLaps":2}')
RM_onSetTotalLaps(0, '{"laps":3}')
startRace()
lap(1); lap(2); lap(3); lap(4)
steward(0, 1, 'time', { seconds = 5 })
check(driver(1).penaltySeconds == 5 and driver(1).pitServeBy == driver(1).currentLap + 2,
  'under Serve in pits Required, the window opens as for any penalty seconds')
steward(0, 1, 'time', { seconds = -5 })
check(driver(1).pitServeBy == nil, 'and taking it all off closes it')
RM_onSetCheckpointSkip(0, '{"enabled":false}')

-- ---------------------------------------------------------------------------
-- 5. A car already home is reclassified
-- ---------------------------------------------------------------------------
seconds(1); lap(1)
seconds(1); lap(2)
seconds(1); lap(3)
seconds(1); lap(4)
-- Alice, Bob, Cara and Dan on lap 3, the last.
seconds(1); lap(1)
seconds(0.5); lap(2)
check(driver(1).status == 'finished' and driver(2).status == 'finished', 'Alice and Bob are home')
check(order():sub(1, 3) == '1,2', 'Alice won on the road (got ' .. order() .. ')')
steward(0, 1, 'time', { seconds = 3, reason = 'Track limits' })
check(driver(1).penaltySeconds == 3, 'a finisher can be penalised while the race runs')
check(order():sub(1, 3) == '2,1', 'and Bob, 0.5 s behind, now wins (got ' .. order() .. ')')
chatClear()
steward(0, 1, 'lap', { laps = 1 })
check(chatTo(0, 'Alice has finished') ~= nil, 'no lap is given to a finisher')

seconds(1); lap(3)
seconds(1); lap(4)
seconds(6)
check(lastState.phase == 'finished', 'the race is over')
check(resultsText ~= nil, 'the results are written')
check(resultsText and resultsText:find('Alice +3.0s time penalty (Track limits)', 1, true) ~= nil,
  'the results file lists race control\'s time penalty')
check(resultsText and resultsText:find('(+3.0s pen)', 1, true) ~= nil,
  'and the penalty beside the race time')

-- ---------------------------------------------------------------------------
-- 6. The results file lists the laps
-- ---------------------------------------------------------------------------
RM_onResetLeaderboard(0)
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":20}')
startRace()
lap(1); lap(2); lap(3); lap(4)
lap(1); lap(2); lap(3)
steward(0, 4, 'lap', { laps = 1, reason = 'Scoring error' })
RM_onCaution(0)
lap(1); lap(2); lap(3); lap(4)
steward(0, 4, 'lap', { laps = 1 })
endRace()
check(resultsText and resultsText:find('Dan +1 lap (Scoring error)', 1, true) ~= nil,
  'the results file lists a lap given under green')
check(resultsText and resultsText:find('Race control, caution 1: Dan +1 lap', 1, true) ~= nil,
  'and one awarded under a caution, with the caution\'s credits: '
    .. tostring(resultsText and resultsText:match('[^\n]*caution 1[^\n]*')))

-- ---------------------------------------------------------------------------
-- 7. Behind a pace lap: currentLap counts crossings, every message has the
--    board's lap, and the pace lap is not one to take
-- ---------------------------------------------------------------------------
local function behindPace()
  seconds(6)
  RM_onResetLeaderboard(0)
  RM_onSetSpectating(0, '{"spectating":true}')
  RM_onSetPaceLap(0, '{"enabled":true}')
  RM_onGenerateGrid(0)
  RM_onStartRace(0)
  seconds(20)
  RM_onSetFlag(0, '{"flag":"green"}')
  seconds(1)
  lap(1); lap(2); lap(3); lap(4)
  chatClear()
  lapCredits = {}
end
behindPace()
check(driver(4).currentLap == 2, 'Dan is on lap 1, his second crossing to come')
steward(0, 4, 'lap', { laps = -1 })
check(driver(4).currentLap == 2 and lapCredits[4] == nil and chatTo(0, 'Dan is on lap 1') ~= nil,
  'no lap is taken from lap 1, as without a pace lap')
steward(0, 4, 'lap', { laps = 1 })
check(chatTo(-1, 'Race control: Dan +1 lap. Now on lap 2.') ~= nil, 'given one, he is on lap 2')
check(chatHas('Race control: Dan +1 lap, now on lap 2, by Admin') ~= nil, 'and race control is told so')
check(lapCredits[4] and lapCredits[4].lap == 3, 'his client gets the crossing it counts from')
steward(0, 4, 'lap', { laps = -1 })
check(driver(4).currentLap == 2 and chatTo(-1, 'Dan -1 lap. Now on lap 1.') ~= nil, 'and it can be taken back')

seconds(60)
lap(1); lap(2); lap(3); lap(4)
RM_onCaution(0)
lap(1)
check(chatHas('CAUTION IS OUT on lap 2:') ~= nil, 'the caution names the lap the leader completed')
lap(2); lap(3); lap(4)
report(1, 4, 2, 0.6)
report(2, 4, 1, 10.0)
report(3, 4, 2, 5.0)
report(4, 4, 1, 90.0)
seconds(1)
check(chatHas('Cara passed Bob under caution (lap 3)') ~= nil, 'a pass under it, the lap it was on')
RM_onPitStop(1, '{"stall":1}')
resultsText = nil
endRace()
check(resultsText and resultsText:find('Passed under caution: Cara on Bob, lap 3', 1, true) ~= nil,
  'the results file has the same')
check(resultsText and resultsText:find('Pitted under caution 1: Alice, lap 3', 1, true) ~= nil,
  'and for a stop')

RM_onSetRaceLimits(0, '{"laps":20,"seconds":60,"mode":"timed"}')
behindPace()
seconds(70)
lap(1)
local final = notices[-1] and notices[-1].sub or ''
check(lastState.lastLapNum == 3 and final:find('finishes at the end of lap 2.', 1, true) ~= nil,
  'a timed race names its last lap as the board does (got ' .. final .. ')')
endRace()
RM_onSetPaceLap(0, '{"enabled":false}')

print(string.format('race_control_adjust_test: %d checks, %d failures', checks, fails))
os.remove(RULES_FILE)
if fails > 0 then os.exit(1) end
