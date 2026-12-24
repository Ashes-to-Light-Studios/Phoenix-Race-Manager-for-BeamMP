-- Headless test for AFTER THE RACE (server/RaceManager/review.lua), run against
-- the real server plugin: provisional results, race control's late rulings, and
-- the drivers' reports. Run from the repo root: lua5.3 tests/review_test.lua
--
--   * A RESULT WORKED OUT AGAIN with nothing ruled on is the first one, byte for
--     byte, whatever has been changed for the next race since.
--   * THE LIVE RACE IS NEVER TOUCHED by one, also when working it out fails.
--   * EVERY RULING REACHES EVERYTHING: the board, the server's file, the admins'
--     copies, the cup, the lap records, Discord and the League Manager.
--   * OFF AS SHIPPED: a server that sets nothing sees what it saw before.

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; io.write('FAIL: ' .. msg .. '\n') end
end

local DATA = 'Resources/Server/PhoenixRM Server/Data'
os.remove(DATA .. '/rules.json')
os.remove(DATA .. '/cup.json')

-- The clock is the test's, and days off the real one: review times run in
-- minutes, and no date may come from anywhere else.
local realTime, now = os.time, os.time() - 300000
os.time = function (t) return t and realTime(t) or now end

local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan', [5] = 'Mod' }
local state, own, sent, chat, timers, printed = nil, {}, {}, {}, {}, {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (to, msg) chat[#chat + 1] = { to = to, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (to, event, payload)
    if event == 'RM_Update' then
      own[to] = payload
      if to == -1 then state = payload end
    end
    sent[#sent + 1] = { to = to, event = event, p = payload }
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function (name) timers[name] = true end,
  CancelEventTimer = function (name) timers[name] = nil end,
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
print = function (...) printed[#printed + 1] = table.concat({ ... }, ' ') end

dofile('server/RaceManager/main.lua')
local review = require('review')
local race = require('discord').host.race

-- What each link is handed, in order, and what it would read off the race. Both
-- have tests of their own. The real ones push the panel's state as they queue.
local discord, league = {}, {}
local function link(list)
  return function (kind, d)
    require('discord').host.pushAdmins()
    list()[#list() + 1] = { kind = kind, d = d, track = race.layout and race.layout.name, laps = race.totalLaps }
    return true
  end
end
race.discordPost = link(function () return discord end)
race.prlmSession = link(function () return league end)

local function said(text, to)
  for _, c in ipairs(chat) do
    if (to == nil or c.to == to) and c.msg:find(text, 1, true) then return c.msg end
  end
end
local function logged(text)
  for _, l in ipairs(printed) do if l:find(text, 1, true) then return l end end
end
local function clear() chat, sent, discord, league, printed = {}, {}, {}, {}, {} end
local function last(event, to)
  for i = #sent, 1, -1 do
    local s = sent[i]
    if s.event == event and (to == nil or s.to == to) then return s.p end
  end
end
local function count(event, to)
  local n = 0
  for _, s in ipairs(sent) do if s.event == event and (to == nil or s.to == to) then n = n + 1 end end
  return n
end
local function json(t)
  local parts = {}
  for k, v in pairs(t) do
    parts[#parts + 1] = string.format('"%s":%s', k, type(v) == 'string' and ('"' .. v .. '"') or tostring(v))
  end
  return '{' .. table.concat(parts, ',') .. '}'
end
local function driver(pid)
  for _, d in ipairs(state.drivers) do if d.id == pid then return d end end
end
local function board()
  local out = {}
  for _, d in ipairs(state.drivers) do
    if d.status == 'finished' or d.status == 'dnf' or d.status == 'dsq' then out[#out + 1] = d.name end
  end
  return table.concat(out, ' ')
end
local function read(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local s = f:read('a')
  f:close()
  return s
end
local function steward(pid, action, extra, by)
  local t = { pid = pid, action = action }
  for k, v in pairs(extra or {}) do t[k] = v end
  RM_onSteward(by or 0, json(t))
end
local function op(name, n, by) RM_onReviewOp(by or 0, json({ op = name, n = n })) end
local function rule(key, value, by) RM_onSetReviewRule(by or 0, json({ key = key, value = value })) end
local function report(pid, about, extra)
  local t = { pid = about }
  for k, v in pairs(extra or {}) do t[k] = v end
  RM_onReport(pid, json(t))
end
local function wait(seconds)
  for _ = 1, seconds do
    now = now + 1
    if timers.RM_ReviewTick then RM_ReviewTick() end
  end
end
-- The rows of the results table, as "P1 Bob".
local function order(text)
  local out, on = {}, false
  for l in (text or ''):gmatch('[^\n]*') do
    if l:find('--- RACE RESULTS', 1, true) or l:find('--- HEAT', 1, true) then on = true
    elseif on and l == '' then break
    elseif on then
      local pos, name = l:match('^(%u+%d*)%s+P?%d*%-*%s+(%a+)')
      if pos and pos ~= 'Pos' then out[#out + 1] = pos .. ' ' .. name end
    end
  end
  return table.concat(out, ', ')
end

local function lap(pid, time) RM_onLap(pid, '{"lapTime":' .. (time or 60 + pid) .. '}') end
local function tick(n) for _ = 1, n do RM_Tick() end end
local function green()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  for _ = 1, 70 do
    if state.phase == 'racing' then return end
    RM_CountdownTick()
  end
end
-- Three laps, Alice then Bob then Cara then Dan, half a second apart.
local function run(laps)
  for _ = 1, laps or 3 do
    for pid = 1, 4 do
      if driver(pid) and driver(pid).status ~= 'dnf' then lap(pid) end
      tick(5)
    end
  end
end
local function flag()
  tick(80)
  check(state.phase == 'finished', 'the race has closed (it is ' .. tostring(state.phase) .. ')')
end

local GATES = '[{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0},'
  .. '{"x":100,"y":100,"z":0,"hx":0,"hy":-1}]'
local PITS = ',"pits":[{"x":-50,"y":0,"z":0,"hx":0,"hy":1}]'

onInit()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetSpectating(5, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":3}')
RM_onSetPaceLap(0, '{"enabled":false}')
RM_onSetResultsSave(0, '{"admins":true,"server":true}')
RM_onSaveLayout(0, '{"name":"Rev","width":20,"checkpoints":' .. GATES .. PITS .. '}')
RM_onSaveLayout(0, '{"name":"Other","width":20,"checkpoints":' .. GATES .. PITS .. '}')
RM_onLoadLayout(0, '{"name":"Rev"}')
RM_onCupStart(0, '{"name":"Winter"}')

-- ---------------------------------------------------------------------------
-- 1. As shipped: final at the flag, and nothing new to see
-- ---------------------------------------------------------------------------
check(race.reviewMinutes == 0 and race.driverReports == false, 'both settings ship off')
RM_onRequestState(1)
check(own[1].review == nil, 'nothing about it goes out before a race')
green()
clear()
steward(1, 'reinstate')
check(#chat == 0, 'reinstate is not a ruling for a running race')
run()
flag()
check(board() == 'Alice Bob Cara Dan', 'Alice wins (got ' .. board() .. ')')
local first = last('RM_ResultsFile', 0)
check(first.text:match('\n (%d+%-%d+%-%d+)') == os.date('%Y-%m-%d', now), 'the file has the race\'s date')
local path = DATA .. '/results/' .. first.name
check(read(path) == first.text, 'the server has the same file as the admin')
check(not first.text:find('PROVISIONAL') and not first.text:find('FINAL') and not first.text:find('CORRECTED'),
  'the file says nothing new')
check(said('PROVISIONAL') == nil, 'and neither does chat')
check(#discord == 1 and discord[1].d.standing == nil and discord[1].d.ends == nil, 'nor Discord')
check(#league == 1 and not league[1].d.hold and league[1].d.corrected == nil, 'the League Manager gets it at once')
check(state.review == nil, 'final at the flag, nothing about it is on the board')
check(timers.RM_ReviewTick == nil, 'no timer runs')

-- ---------------------------------------------------------------------------
-- 2. A late ruling, everywhere
-- ---------------------------------------------------------------------------
local cupBefore = last('RM_CupUpdate', -1)
clear()
steward(1, 'time', { seconds = 10, reason = 'Contact' })
check(board() == 'Bob Cara Dan Alice', '+10s drops Alice to last (got ' .. board() .. ')')
check(driver(1).penaltySeconds == 10, 'her row shows the penalty')
check(state.review.state == 'corrected' and state.review.minutes == 0 and state.review.reports == false
  and state.review.take == nil and state.review.field == nil, 'every panel says the results were corrected, no more')
check(said('After the race: Alice +10.0s time penalty (Contact). Now P4, was P1.', -1), 'chat says what and where')
check(said('Race control: Alice +10.0s time penalty (Contact) after the race, by Admin', 0), 'race control sees by whom')
check(last('RM_Notice', 1) and last('RM_Notice', 1).msg:find('AFTER THE RACE: +10.0s', 1, true), 'Alice is told herself')
local second = last('RM_ResultsFile', 0)
check(second and second.name == first.name, 'the admin\'s copy is replaced, under the same name')
check(read(path) == second.text, 'and the server\'s')
check(order(second.text) == 'P1 Bob, P2 Cara, P3 Dan, P4 Alice', 'in the new order (got ' .. order(second.text) .. ')')
check(second.text:find('CORRECTED at %d%d:%d%d, after the race'), 'the header says it was corrected')
check(second.text:find('After the race: Alice +10.0s time penalty (Contact)', 1, true), 'and lists the ruling')
check(second.text:match('\n (%d+%-%d+%-%d+ %d+:%d+:%d+)') == first.text:match('\n (%d+%-%d+%-%d+ %d+:%d+:%d+)'),
  'the date is still the race\'s')
local cup = last('RM_CupUpdate', -1)
local function points(c, name)
  for _, s in ipairs(c.standings) do if s.name == name then return s.total end end
end
check(points(cupBefore, 'Alice') == 30 and points(cup, 'Alice') == 23 and points(cup, 'Bob') == 30,
  'the cup round is scored again')
check(cup.round == cupBefore.round, 'and is still the same round')
check((read(DATA .. '/cup.json') or ''):find('"racePts": 23', 1, true) ~= nil, 'saved')
check(#discord == 1 and discord[1].d.standing == 'corrected', 'Discord is told it is corrected')
check(discord[1].d.after[1] == 'Alice +10.0s time penalty (Contact)', 'and what was ruled')
check(discord[1].d.results.text == second.text, 'with the new file')
check(#league == 1 and league[1].d.hold == true and league[1].d.corrected == 1, 'the League Manager\'s copy waits')
check(timers.RM_ReviewTick, 'on a timer')

local post = discord[1].d.post
clear()
steward(2, 'dq', { reason = 'Wall ride' })
check(board() == 'Cara Dan Alice Bob', 'a disqualified driver goes last (got ' .. board() .. ')')
check(driver(2).status == 'dsq' and driver(2).outReason == 'Disqualified - Wall ride', 'and is shown as one')
check(discord[1].d.post == post, 'Discord gets the same race\'s post each time, to edit it')
check(said('lap record') == nil, 'the lap record stands: Alice set it')
local rows = {}
RM_onRecordsRequest(0, '{"name":"Rev"}')
for _, r in ipairs((last('RM_Records', 0) or {}).laps or {}) do rows[#rows + 1] = r.driver end
check(table.concat(rows, ' ') == 'Alice Cara Dan', 'Bob\'s lap is off the board (got ' .. table.concat(rows, ' ') .. ')')
clear()
wait(119)
check(#league == 0, 'the League Manager still waits after 119 seconds')
wait(2)
check(#league == 1 and league[1].d.hold == false and league[1].d.corrected == 1,
  'and gets one corrected copy two minutes after the last ruling')
wait(1)
check(timers.RM_ReviewTick == nil, 'then the timer stops')
clear()
steward(4, 'time', { seconds = 1 })
check(league[1].d.corrected == 2 and league[1].d.hold, 'the next one is the second correction')
wait(121)
check(#league == 2 and league[2].d.corrected == 2 and not league[2].d.hold, 'and is sent as that')

-- ---------------------------------------------------------------------------
-- 3. Each ruling, and what is refused
-- ---------------------------------------------------------------------------
local function refused(pid, action, extra, why)
  clear()
  local was = board()
  steward(pid, action, extra)
  check(said('Not done: ', 0) and said(why, 0), action .. ' is refused: ' .. why .. ' (got '
    .. tostring(said('Not done', 0)) .. ')')
  check(board() == was and #discord == 0, 'and changes nothing')
end
refused(1, 'black', {}, 'black flags are for a running race')
refused(1, 'putin', {}, 'only for a race under way')
refused(9, 'time', { seconds = 5 }, 'that driver was not in the race')
refused(0, 'time', { seconds = 5 }, 'that driver was not in the race')
refused(3, 'time', { seconds = 0 }, 'add or remove 0.1 to 600 seconds')
refused(3, 'time', { seconds = 601 }, 'add or remove 0.1 to 600 seconds')
refused(3, 'time', { seconds = -5 }, 'Cara has no time penalty to take off')
refused(2, 'time', { seconds = 5 }, 'Bob is disqualified')
refused(2, 'dq', {}, 'Bob is already disqualified')
refused(3, 'reinstate', {}, 'Cara is not disqualified')
refused(3, 'lap', { laps = 1 }, 'cannot have more laps than the most anyone ran')
refused(3, 'lap', { laps = 11 }, 'give or take 1 to 10 laps')
refused(3, 'lap', { laps = -4 }, 'has not that many laps to take')

clear()
steward(3, 'lap', { laps = -1 })
check(board() == 'Dan Alice Cara Bob', 'a lap down is behind the lead lap (got ' .. board() .. ')')
check(said('After the race: Cara -1 lap. Now P3, was P1.', -1), 'and chat says so')
check(driver(3).currentLap == 2 and driver(3).down == 1 and driver(1).down == 0,
  'and the panel shows her on 2 laps, a lap down')
steward(3, 'lap', { laps = 1 })
check(board() == 'Cara Dan Alice Bob', 'given back, she is where she was (got ' .. board() .. ')')
check(driver(3).currentLap == 3, 'on all 3 laps again')
clear()
steward(1, 'time', { seconds = -99 })
check(driver(1).penaltySeconds == nil or driver(1).penaltySeconds == 0, 'time off stops at none')
check(said('Alice -10.0s time penalty removed', -1), 'and says how much came off')
check(board() == 'Alice Cara Dan Bob', 'Alice is back in front (got ' .. board() .. ')')
clear()
steward(2, 'reinstate')
check(board() == 'Alice Bob Cara Dan', 'reinstated, Bob is where he finished (got ' .. board() .. ')')
check(driver(2).status == 'finished' and driver(2).outReason == nil, 'as a finisher')
RM_onRecordsRequest(0, '{"name":"Rev"}')
rows = {}
for _, r in ipairs((last('RM_Records', 0) or {}).laps or {}) do rows[#rows + 1] = r.driver end
check(table.concat(rows, ' ') == 'Alice Bob Cara Dan', 'and his lap is on the board again')
check(points(last('RM_CupUpdate', -1), 'Bob') == 27, 'with his points')

-- Nobody but an admin, of either tier.
clear()
steward(1, 'dq', {}, 2)
op('undo', 1, 2)
rule('reviewMinutes', 5, 2)
check(board() == 'Alice Bob Cara Dan' and race.reviewMinutes == 0, 'a driver can do none of it')

-- ---------------------------------------------------------------------------
-- 4. Undone, one by one
-- ---------------------------------------------------------------------------
local view = review.view()
check(#view.rulings == 7 and view.rulings[1].what == 'reinstated' and view.rulings[1].by == 'Admin',
  'race control sees every ruling, the newest first (got ' .. #view.rulings .. ')')
check(#view.drivers == 4 and view.drivers[1].name == 'Alice' and view.drivers[1].place == 1
  and view.drivers[1].laps == 3, 'and every driver in the race, in order')
check(view.state == 'final' and view.minutes == 0 and view.reports == false and view.most == 3,
  'with the settings, and the most laps anyone ran')
for i = #view.rulings, 1, -1 do
  op('undo', view.rulings[i].n)
  check(review.view().drivers[1].laps == 3, 'nobody ends up with more laps than were run')
end
check(#review.view().rulings == 0, 'each can be withdrawn, the oldest first too')
check(board() == 'Alice Bob Cara Dan', 'which leaves the race as it was run')
check(driver(3).currentLap == 3 and driver(3).down == 0, 'laps too')
check(said('ruling withdrawn for Alice (+10.0s time penalty (Contact))', -1), 'chat says which')
clear()
op('undo', 1)
check(said('Not done: that ruling is no longer there', 0), 'one that is gone is refused')
local clean = read(path)
local function body(text) return (text:gsub('\n [A-Z]+ [^\n]*race[^\n]*\n', '\n', 1):gsub('\n FINAL\n', '\n', 1)) end
check(body(clean) == first.text, 'and with every ruling withdrawn the file is the first one again')

-- ---------------------------------------------------------------------------
-- 5. Provisional, until the time runs out
-- ---------------------------------------------------------------------------
rule('reviewMinutes', 10)
check(race.reviewMinutes == 10 and state.review.minutes == 10, 'an admin sets a review time')
rule('reviewMinutes', 500)
check(race.reviewMinutes == 10, 'of up to 120 minutes')
check(read(DATA .. '/rules.json'):find('"reviewMinutes": 10', 1, true) ~= nil, 'kept with the race rules')
green()
clear()
run()
flag()
check(state.review.state == 'provisional' and state.review.left == 600, 'the results are provisional for ten minutes')
check(said('These results are PROVISIONAL for 10 minutes', -1), 'chat says so')
local prov = last('RM_ResultsFile', 0)
local provPath = DATA .. '/results/' .. prov.name
check(prov.text:find('PROVISIONAL until %d%d:%d%d: race control may still change these results'), 'and the file')
check(discord[1].d.standing == 'provisional' and discord[1].d.ends == now + 600, 'and Discord, with when it ends')
check(league[1].d.hold == true and league[1].d.corrected == nil, 'the League Manager waits for the final result')
clear()
steward(1, 'time', { seconds = 10 })
check(discord[1].d.standing == 'provisional', 'a ruling meanwhile leaves them provisional')
check(league[1].d.hold == true and league[1].d.corrected == nil, 'and is no correction')
check(last('RM_ResultsFile', 0).text:find('PROVISIONAL', 1, true), 'in the file too')
clear()
op('more')
check(state.review.left == 900, 'five minutes more')
check(said('The results stay provisional until', -1), 'is said in chat')
clear()
wait(899)
check(state.review.state == 'provisional' and #league == 0, 'still provisional a second before')
wait(1)
check(state.review.state == 'final' and state.review.left == nil, 'then they are final')
check(said('The results are FINAL. P1 Bob, P2 Cara, P3 Dan.', -1), 'chat has the top three')
check(#league == 1 and not league[1].d.hold and league[1].d.corrected == nil, 'and the League Manager gets them, once')
check(#discord == 1 and discord[1].d.standing == 'final' and discord[1].d.ends == nil, 'Discord says final')
check(read(provPath):find('\n FINAL\n', 1, true), 'so does the file')
clear()
op('final')
check(said('Not done: these results are final already', 0), 'there is no second time')
op('more')
check(state.review.state == 'final', 'and no more time')
steward(3, 'dq')
check(discord[1].d.standing == 'corrected' and league[1].d.corrected == 1, 'a ruling after that is a correction')

-- ---------------------------------------------------------------------------
-- 6. The next session makes them final
-- ---------------------------------------------------------------------------
green()
run()
flag()
clear()
for _ = 1, 30 do op('more') end
check(state.review.left == 7200, 'there are never more than two hours left (got ' .. tostring(state.review.left) .. ')')
-- A grid that does not form leaves them open.
for pid = 1, 4 do RM_onSetSpectating(pid, '{"spectating":true}') end
RM_onGenerateGrid(0)
check(state.review.state == 'provisional', 'a grid nobody is in changes nothing')
for pid = 1, 4 do RM_onSetSpectating(pid, '{"spectating":false}') end
clear()
RM_onGenerateGrid(0)
check(said('The results are FINAL', -1) and #league == 1 and not league[1].d.hold,
  'the next grid makes them final, and sends them')
check(state.review.state == nil, 'and closes the race to rulings')
clear()
steward(1, 'time', { seconds = 5 })
check(#discord == 0, 'race control\'s buttons are for the next race now')
RM_onEndRace(0)

-- A correction still waiting goes when the next grid is called.
rule('reviewMinutes', 0)
green()
run()
flag()
steward(1, 'time', { seconds = 10 })
clear()
RM_onGenerateGrid(0)
check(#league == 1 and league[1].d.corrected == 1 and not league[1].d.hold, 'a waiting correction goes with it')
RM_onEndRace(0)

-- Reset ends a race and clears it: nothing is left to review.
rule('reviewMinutes', 10)
green()
clear()
run(2)
RM_onResetLeaderboard(0)
check(last('RM_ResultsFile', 0) and not last('RM_ResultsFile', 0).text:find('PROVISIONAL', 1, true),
  'a race ended by Reset is final at once')
check(#league == 1 and not league[1].d.hold, 'and goes to the League Manager')
check(state.review.state == nil and timers.RM_ReviewTick == nil, 'with no review left open')
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetSpectating(5, '{"spectating":true}')

-- Restart from grid: the stopped race gets none, its rerun does.
green()
run(1)
clear()
RM_onRestartFromGrid(0)
check(state.phase == 'grid' and state.review.state == nil, 'a race stopped to be run again is not reviewed')
RM_onStartCountdown(0)
for _ = 1, 70 do
  if state.phase == 'racing' then break end
  RM_CountdownTick()
end
run()
flag()
local both = last('RM_ResultsFile', 0)
check(both.text:find('RESTART: the race above', 1, true) and state.review.state == 'provisional', 'the rerun is')
clear()
steward(1, 'time', { seconds = 10 })
local again = last('RM_ResultsFile', 0)
check(again.name == both.name and again.text:find('RESTART: the race above', 1, true)
  and again.text:find('After the race: Alice', 1, true), 'and a ruling on it keeps the stopped race above it')
check(read(DATA .. '/results/' .. again.name) == again.text, 'in the server\'s file too')

-- ---------------------------------------------------------------------------
-- 7. Worked out again after everything changed: the same result
-- ---------------------------------------------------------------------------
RM_onSetPaceLap(0, '{"enabled":true}')
RM_onSetHitRule(0, '{"key":"hitsRace","value":true}')
green()
steward(3, 'time', { seconds = 2.5, reason = 'Cut' })
RM_onLap(1, '{"lapTime":30}'); RM_onLap(2, '{"lapTime":30}'); RM_onLap(3, '{"lapTime":30}'); RM_onLap(4, '{"lapTime":30}')
tick(5)
run(2)
steward(4, 'dq', { reason = 'Blocking' })
lap(1); lap(2); lap(3)
clear()
flag()
local before = last('RM_ResultsFile', 0)
local RACE = last('RM_CupUpdate', -1).round
check(before.text:find('PROVISIONAL', 1, true) and before.text:find('Lap %d+: Cara %+2.5s')
  and before.text:find('--- HITS ---', 1, true), 'a race with rulings of its own, and hits scored')
local function rest(text) return (text:gsub('\n PROVISIONAL[^\n]*\n', '\n', 1):gsub('\n FINAL\n', '\n', 1)) end

RM_onSetTotalLaps(0, '{"laps":50}')
RM_onSetPaceLap(0, '{"enabled":false}')
RM_onSetFinishRule(0, '{"after":3,"seconds":30}')
RM_onLoadLayout(0, '{"name":"Other"}')
RM_onCupSetScoring(0, '{"race":[1]}')
race.maxResets, race.jokerEnabled, race.blackFlagSeconds, race.pitStopsRequired = 3, true, 99, 2
race.raceMode, race.raceTimeLimit = 'timed', 3600
RM_onPlayerDisconnect(2)
connected[2] = nil
connected[1] = 'Eve'
RM_onPlayerDisconnect(1)
RM_onPlayerJoin(1)
check(driver(1).name == 'Eve', 'Alice\'s slot has gone to somebody else')
connected[6] = 'Frank'
RM_onPlayerJoin(6)
check(driver(6) ~= nil, 'and somebody new has joined')
-- A derby in between banks a round of its own, and has a hit score of its own.
RM_onSetHitRule(0, '{"key":"hitsDerby","value":true}')
RM_onDerbyFormUp(0)
RM_onDerbyStart(0)
for _ = 1, 3 do RM_DerbyCountdownTick() end
for _, pid in ipairs({ 1, 3, 4 }) do RM_onDerbyDemolished(pid, '{"ago":0}') end
RM_onDerbyEnd(0)
check(last('RM_CupUpdate', -1).round == RACE + 1, 'a derby has been run and scored since')
check(state.review.state == 'provisional', 'which leaves the race open')

for k in pairs(review.host.lapFirsts) do review.host.lapFirsts[k] = nil end
local live = {}
for k, v in pairs(race) do live[k] = v end
clear()
op('final')
local after = last('RM_ResultsFile', 0)
check(rest(after.text) == rest(before.text), 'the final file is the provisional one but for its header')
if rest(after.text) ~= rest(before.text) then
  local a, b = {}, {}
  for l in rest(before.text):gmatch('[^\n]*') do a[#a + 1] = l end
  for l in rest(after.text):gmatch('[^\n]*') do b[#b + 1] = l end
  for i = 1, math.max(#a, #b) do
    if a[i] ~= b[i] then io.write('  was: ', tostring(a[i]), '\n  now: ', tostring(b[i]), '\n') end
  end
end
check(discord[1].track == 'Rev' and discord[1].laps == 3 and league[1].track == 'Rev',
  'the links see the race that was run, not the next one')
local moved = {}
for k, v in pairs(race) do if live[k] ~= v then moved[#moved + 1] = k end end
for k in pairs(live) do if race[k] == nil then moved[#moved + 1] = k end end
check(#moved == 0, 'and nothing of the live race moved (moved: ' .. table.concat(moved, ' ') .. ')')
check(after.text:find('HALF-WAY LEADER: Alice', 1, true) and next(review.host.lapFirsts) == nil,
  'nor its lap leaders, which had gone')
local pushed = 0
for _, p in ipairs(sent) do
  if p.event == 'RM_Update' and p.p.totalLaps ~= 50 then pushed = pushed + 1 end
end
check(count('RM_Update') > 0 and pushed == 0, 'nor was the old race ever pushed to a panel')
check(driver(6) ~= nil and driver(6).name == 'Frank', 'the newcomer is still there')

-- The driver who left is still the one ruled on, and Eve is not touched.
clear()
steward(1, 'dq', { reason = 'Late call' })
after = last('RM_ResultsFile', 0)
check(after.text:find('After the race: Alice disqualified: Late call', 1, true), 'a ruling lands on who drove')
check(driver(1).name == 'Eve' and driver(1).status ~= 'dsq', 'not on who has their slot now')
check(count('RM_Notice', 1) == 0, 'who is not told about it either')
check(driver(6) ~= nil, 'and the newcomer is still there after it')
-- What a driver's race round is worth in the saved cup.
local function banked(name, round)
  for _, e in ipairs(require('discord').host.jsonParse(read(DATA .. '/cup.json')).entries) do
    for _, r in ipairs(e.name == name and e.rounds or {}) do if r.round == round then return r.racePts end end
  end
end
check(banked('Bob', RACE) == 30 and banked('Cara', RACE) == 27 and banked('Alice', RACE) == 0,
  'the round is scored on the points it was run for (got ' .. tostring(banked('Bob', RACE)) .. ')')
check(after.text:find('Scoring: 30P Aggressive', 1, true), 'which the file still names')
check(after.text:match('P1%s+Bob%s+30') ~= nil, 'with the standings as of that round')
-- Dan's disqualification sent him off the track, with laps still to run.
steward(4, 'reinstate')
after = last('RM_ResultsFile', 0)
check(after.text:find('DNF%s+P%d+%s+Dan') and after.text:find('DNF - Reinstated', 1, true),
  'reinstated, a driver sent off the track did not finish')

-- A builder that fails leaves the live race as it was, and says so.
live = {}
for k, v in pairs(race) do live[k] = v end
local hits = race.hitsResults
race.hitsResults = function () error('broken on purpose') end
live.hitsResults = race.hitsResults
clear()
steward(3, 'time', { seconds = 1 })
check(logged('the results file was not written again') and logged('broken on purpose'), 'a fault is printed')
check(#discord == 1 and #league == 1, 'and the rest still goes out')
moved = {}
for k, v in pairs(race) do if live[k] ~= v then moved[#moved + 1] = k end end
check(#moved == 0 and race.standIn == nil, 'with the live race back in place (moved: ' .. table.concat(moved, ' ') .. ')')
race.hitsResults = hits

-- ---------------------------------------------------------------------------
-- 8. The server's file, when somebody edited it
-- ---------------------------------------------------------------------------
clear()
steward(3, 'time', { seconds = 1 })
local mine = last('RM_ResultsFile', 0)
local f = io.open(DATA .. '/results/' .. mine.name, 'a')
f:write('\nnote by hand\n')
f:close()
clear()
now = now + 5
steward(3, 'time', { seconds = 1 })
local beside = last('RM_ResultsFile', 0)
check(beside.name ~= mine.name and read(DATA .. '/results/' .. beside.name) == beside.text,
  'a file edited by hand is left alone, and the results get one of their own')
check(read(DATA .. '/results/' .. mine.name):find('note by hand', 1, true), 'with the note still in it')

-- ---------------------------------------------------------------------------
-- 9. A heat: a ruling moves who transfers
-- ---------------------------------------------------------------------------
connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob', [3] = 'Cara', [4] = 'Dan', [5] = 'Mod' }
RM_onPlayerDisconnect(6)
RM_onResetLeaderboard(0)
for pid = 1, 4 do RM_onPlayerJoin(pid) end
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetSpectating(5, '{"spectating":true}')
RM_onLoadLayout(0, '{"name":"Rev"}')
race.jokerEnabled, race.pitStopsRequired, race.raceMode, race.raceTimeLimit = false, 0, 'laps', 0
RM_onSetTotalLaps(0, '{"laps":3}')
RM_onSetHeats(0, '{"count":2,"transfer":1}')
RM_onSetHeatDraw(0, '{"mode":"random"}')
RM_onDrawHeats(0)
local function heat(n)
  RM_onSetHeatCurrent(0, '{"heat":' .. n .. '}')
  local field = {}
  for pid = 1, 4 do if driver(pid).heat == n then field[#field + 1] = pid end end
  green()
  for _ = 1, 3 do for _, pid in ipairs(field) do lap(pid) tick(5) end end
  flag()
  return field
end
local one = heat(1)
check(#one == 2 and driver(one[1]).transferred == true and not driver(one[2]).transferred, 'the heat\'s winner transfers')
check(#review.view().drivers == 2, 'race control has that heat\'s drivers, and no others')
clear()
steward(one[1], 'time', { seconds = 10 })
check(not driver(one[1]).transferred and driver(one[2]).transferred == true, 'a ruling changes who does')
check(said('HEAT 1: ', -1) and said(driver(one[2]).name .. ' now transfers', -1)
  and said(driver(one[1]).name .. ' no longer transfers', -1), 'and chat says who')
check(driver(one[1]).heatPos == 2 and driver(one[2]).heatPos == 1, 'with their places in the heat')

-- Anything that goes wrong leaves the race as it was ruled before.
local place = race.heatResult
race.heatResult = function () error('broken on purpose') end
local held = #review.view().rulings
clear()
steward(one[2], 'dq')
check(said('Not done: the server could not do it: see its console', 0) and logged('broken on purpose'),
  'a ruling that cannot be worked out says so')
race.heatResult = place
check(#review.view().rulings == held and driver(one[2]).status == 'finished' and #discord == 0, 'and is not made')
clear()
op('undo', review.view().rulings[1].n)
check(driver(one[1]).transferred == true, 'after which rulings work again')
steward(one[1], 'dq')
local through = connected[one[2]]
RM_onPlayerDisconnect(one[2])
connected[one[2]] = nil

local two = heat(2)
connected[one[2]] = through
RM_onPlayerJoin(one[2])
check(driver(one[2]).transferred == true, 'a driver who leaves and comes back still transfers, as ruled')
clear()
check(#review.view().drivers == 2 and review.view().drivers[1].name == driver(two[1]).name
  and review.view().drivers[1].place == 1, 'heat 2 has its own two, from P1')
steward(one[1], 'time', { seconds = 5 })
check(said('Not done: that driver was not in the race', 0), 'a driver of the first heat cannot be ruled on now')
steward(two[1], 'dq')
op('final')
RM_onSetHeatCurrent(0, '{"heat":0}')
RM_onSetGridMode(0, '{"mode":"heats"}')
RM_onGenerateGrid(0)
local front = {}
for pid = 1, 4 do if driver(pid).gridPos <= 2 then front[#front + 1] = pid end end
table.sort(front)
local want = { one[2], two[2] }
table.sort(want)
check(table.concat(front, ' ') == table.concat(want, ' '), 'the feature starts with who transfers after the rulings (got '
  .. table.concat(front, ' ') .. ', want ' .. table.concat(want, ' ') .. ')')
RM_onEndRace(0)
RM_onSetHeats(0, '{"count":0,"transfer":0}')

-- ---------------------------------------------------------------------------
-- 10. Reports from drivers
-- ---------------------------------------------------------------------------
rule('reviewMinutes', 0)
green()
clear()
report(2, 1)
check(last('RM_Notice', 2).msg == 'NOT REPORTED: Reports are off on this server.',
  'reports are off as shipped')
RM_onEndRace(0)
rule('driverReports', true)
check(race.driverReports == true and state.review.reports == true, 'an admin turns them on')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(5, '{"password":"tuesday"}')
RM_onGenerateGrid(0)
clear()
report(2, 1)
check(last('RM_Notice', 2).msg:find('NOT REPORTED: ', 1, true) == 1, 'there is nothing to report on the grid')
RM_onStartCountdown(0)
for _ = 1, 70 do
  if state.phase == 'racing' then break end
  RM_CountdownTick()
end
check(state.review.take == true, 'during a race drivers can')
lap(1); lap(2); lap(3); lap(4)
clear()
report(2, 1, { note = '  Punted ^4me   off at T3  ' })
check(last('RM_Notice', 2).msg == 'REPORTED TO RACE CONTROL: Alice, lap 2' and last('RM_Notice', 2).sub == nil,
  'the driver is told it went')
check(said('REPORT 1: Bob reports Alice, lap 2: Punted 4me off at T3', 0) and said('REPORT 1:', 5),
  'race control is, admin and moderator')
check(said('REPORT', 1) == nil and said('REPORT', 3) == nil and said('REPORT', -1) == nil and last('RM_Notice', 1) == nil,
  'nobody else is, least of all who it is about')
check(count('RM_Review', 0) == 1 and count('RM_Review', 5) == 1 and count('RM_Review', 2) == 0 and count('RM_Review', -1) == 0,
  'nor is the list sent to anyone else')
local e = last('RM_Review', 0).list[1]
check(e.n == 1 and e.by == 'Bob' and e.name == 'Alice' and e.pid == 1 and e.lap == 2 and e.state == 'open'
  and e.note == 'Punted 4me off at T3', 'with who, about whom, the lap and the note')
local function no(pid, about, why)
  clear()
  report(pid, about)
  local n = last('RM_Notice', pid)
  check(n and n.msg:find('NOT REPORTED: ', 1, true) == 1 and n.msg:find(why, 1, true), 'refused: ' .. why .. ' (got ' .. tostring(n and n.msg) .. ')')
  check(count('RM_Review') == 0, 'and race control is not bothered')
end
no(2, 1, 'Wait a few seconds')
now = now + 10
no(2, 2, 'That is you')
no(2, 0, 'Pick a driver who was in the race')
no(2, 77, 'Pick a driver who was in the race')
no(0, 1, 'Only a driver in the race')
for _ = 1, 4 do now = now + 10 report(2, 3) end
now = now + 10
no(2, 3, 'You have sent 5 reports')
for _, junk in ipairs({ '', '{', '[]', '7', string.rep('x', 2000), '{"pid":{}}', '{"pid":1,"note":7,"lap":{}}' }) do
  RM_onReport(4, junk)
end
RM_onReport(4, nil)
RM_onReviewOp(0, nil)
RM_onReviewOp(0, '{"op":"nonsense"}')

-- A ruling made from the report settles it, during the race and after it.
clear()
steward(1, 'time', { seconds = 5, reason = 'Contact', report = 1 })
e = last('RM_Review', 0).list
check(e[#e].state == 'ruled' and e[#e].outcome:find('+5.0s time penalty', 1, true), 'a ruling settles the report it was made on')
check(last('RM_Notice', 2) and last('RM_Notice', 2).msg:find('YOUR REPORT ON Alice: race control ruled +5.0s', 1, true) == 1,
  'and who made it hears, in the line the panel shows')
clear()
op('dismiss', 2, 5)
check(last('RM_Review', 0).list[#last('RM_Review', 0).list - 1].state == 'closed', 'a moderator can close one with no action')
check(last('RM_Notice', 2).msg:find(': race control looked at it, no action.', 1, true) and said('no action, by Mod', 0),
  'which is said to both')
clear()
op('dismiss', 2)
check(said('Not done: that report is settled already', 0), 'once')
run(2)
flag()
check(state.review.take == true and #review.view().list >= 5, 'after the race the reports are still there, and still taken')
RM_onPlayerDisconnect(4)
connected[4] = 'Gil'
RM_onPlayerJoin(4)
local who = {}
for i, d in ipairs(state.review.field) do who[i] = d.place .. ' ' .. d.name end
check(driver(4).name == 'Gil' and table.concat(who, ', ') == '1 Bob, 2 Cara, 3 Dan, 4 Alice',
  'every panel can list who drove, not who has their slot now (got ' .. table.concat(who, ', ') .. ')')
no(4, 1, 'Only a driver in the race')
RM_onSetReviewRule(0, '{"key":"totalLaps","value":9}')
check(race.totalLaps == 3, 'no other rule can be set through these')
clear()
report(3, 4, { lap = 2 })
check(said('REPORT', 0) and said('Cara reports Dan, lap 2, after the race', 0), 'the driver names the lap')
local n = last('RM_Review', 0).list[1].n
clear()
steward(4, 'dq', { reason = 'Wrecking', report = n })
check(last('RM_Review', 0).list[1].state == 'ruled' and last('RM_Notice', 3).msg:find('YOUR REPORT ON Dan: ', 1, true),
  'a late ruling settles one too')
clear()
op('undo', last('RM_Review', 0) and last('RM_Review', 0).rulings[1].n or review.view().rulings[1].n)
check(last('RM_Review', 0).list[1].state == 'open' and last('RM_Review', 0).list[1].outcome == nil,
  'withdrawn, the report is open again')
RM_onPlayerDisconnect(4)
connected[4] = 'Dan'
RM_onPlayerJoin(4)
RM_onRequestState(5)
check(last('RM_Review', 5) ~= nil, 'an admin whose panel reloads gets the list again')
clear()
RM_onRequestState(3)
check(last('RM_Review', 3) == nil, 'a driver does not')
rule('reviewMinutes', 5)
clear()
RM_onGenerateGrid(0)
check(#(last('RM_Review', 0).list or {}) == 0, 'the next grid has none')
green()
run()
flag()
check(said('To report an incident, use Report in the PhoenixRM App', -1), 'the provisional line says how')
op('final')
no(3, 4, 'until its results are final')
check(state.review.take == nil, 'once they are final the time to report is over')

-- A stage has a time to change and no laps to give.
RM_onSetPointToPoint(0, '{"enabled":true}')
green()
check(state.pointToPoint == true, 'a point-to-point stage is run')
for pid = 1, 4 do lap(pid) tick(5) end
flag()
check(#review.view().drivers == 4 and review.view().most == nil, 'race control is offered no laps on it')
refused(1, 'lap', { laps = -1 }, 'a point-to-point stage has no laps to give')
steward(1, 'time', { seconds = 10 })
check(board() == 'Bob Cara Dan Alice', 'and can still change a time (got ' .. board() .. ')')
RM_onSetPointToPoint(0, '{"enabled":false}')

-- A note in any language, cut at a character.
now = now + 10
RM_onEndRace(0)
green()
clear()
report(1, 2, { note = string.rep('\u{44F}', 100) })
e = last('RM_Review', 0).list[1]
check(utf8.len(e.note) == 80, 'a note is cut at 80 characters, not bytes')
report(3, 2, { note = 'bad \xff byte' })
check(utf8.len(last('RM_Review', 0).list[1].note), 'and is always valid text')
RM_onPlayerDisconnect(1)
connected[1] = nil
connected[1] = 'Zed'
RM_onPlayerJoin(1)
clear()
op('dismiss', 1)
check(last('RM_Notice', 1) == nil, 'who has the reporter\'s slot now is told nothing')

-- ---------------------------------------------------------------------------
-- 11. Lap history (laps.lua): a ruling moves the finishing order, never a lap
-- ---------------------------------------------------------------------------
do
  local laps = require('laps')
  -- The drivers in the table under `title` in a results file, or 'none'.
  local function listed(text, title)
    local _, at = text:find('--- ' .. title .. ' ---\n', 1, true)
    if not at then return 'none' end
    local out = {}
    for l in text:sub(at + 1):gmatch('([^\n]*)\n') do
      if l == '' then break end
      out[#out + 1] = l:match('^(%a+)%s+%d')
    end
    return table.concat(out, ' ')
  end
  -- What the Laps panel shows of the drivers: each with the place, or why there is
  -- none. It asks as the panel does, and is answered only when something changed.
  local held, shown = { id = 0, total = 0, rev = -1 }, nil
  local function panel()
    now = now + 1   -- it is answered so many times a second
    sent = {}
    RM_onLapsRequest(0, json({ id = held.id, have = held.total, rev = held.rev }))
    local d, out = last('RM_Laps', 0), {}
    if d then
      held = d
      for _, c in ipairs(d.cars) do out[#out + 1] = c.name .. ' ' .. tostring(c.out or c.place) end
      table.sort(out)
      shown = table.concat(out, ', ')
    end
    return shown
  end
  local function panelIs(want, what)
    local got = panel()
    check(got == want, what .. ' (got ' .. tostring(got) .. ')')
    sent = {}
    panel()
    check(last('RM_Laps', 0) == nil, 'and is sent nothing while nothing changes')
  end
  local function admins() return last('RM_ResultsFile', 0).text end
  local function server() return read(DATA .. '/results/' .. last('RM_ResultsFile', 0).name) end
  local function go(phase)
    RM_onStartCountdown(0)
    for _ = 1, 70 do
      if state.phase == phase then return end
      RM_CountdownTick()
    end
  end

  rule('reviewMinutes', 0)
  RM_onEndRace(0)
  RM_onStartQualifying(0)
  go('qualifying')
  for _ = 1, 3 do for pid = 1, 4 do lap(pid) tick(5) end end
  RM_onEndRace(0)
  green()
  clear()
  run()
  flag()
  local before = admins()
  check(listed(before, 'QUALIFYING LAPS') == 'Zed Bob Cara Dan' and listed(before, 'LAP TIMES') == 'Zed Bob Cara Dan',
    'the first file has the laps of qualifying and of the race')
  panelIs('Bob 2, Cara 3, Dan 4, Zed 1', 'and the Laps panel the finishing order')

  clear()
  steward(1, 'time', { seconds = 10 })
  check(listed(admins(), 'LAP TIMES') == 'Bob Cara Dan Zed', 'corrected, the laps are in the new order (got '
    .. listed(admins(), 'LAP TIMES') .. ')')
  check(listed(admins(), 'QUALIFYING LAPS') == 'Zed Bob Cara Dan', 'and the qualifying laps are still in it')
  panelIs('Bob 1, Cara 2, Dan 3, Zed 4', 'the Laps panel is sent the new order too')
  steward(2, 'dq')
  panelIs('Bob DSQ, Cara 1, Dan 2, Zed 3', 'and who is out of it')
  for _ = 1, 2 do op('undo', review.view().rulings[1].n) end
  check((admins():gsub('\n CORRECTED[^\n]*', '', 1)) == before, 'with both withdrawn it is the first file again, laps and all')
  panelIs('Bob 2, Cara 3, Dan 4, Zed 1', 'and so is the panel')

  -- The race after has no use for that qualifying, corrected or not.
  green()
  run()
  flag()
  steward(1, 'time', { seconds = 10 })
  check(listed(admins(), 'LAP TIMES') == 'Bob Cara Dan Zed' and listed(admins(), 'QUALIFYING LAPS') == 'none',
    'the next race\'s corrected file has its own laps alone')

  -- Too big to send with its laps: an admin's copy goes without them, as the first
  -- one does, and the race before a restart is without its own.
  local says = laps.MARKS[1].says
  laps.MARKS[1].says = ('x'):rep(60000)
  green()
  run(2)
  RM_onRestartFromGrid(0)
  go('racing')
  run()
  flag()
  steward(1, 'time', { seconds = 10 })
  clear()
  steward(1, 'time', { seconds = 1 })
  local sentCopy = last('RM_ResultsFile', 0)
  check(sentCopy ~= nil and #sentCopy.text < 60000, 'a corrected copy that is too big goes without the laps')
  local text = sentCopy and sentCopy.text or ''
  local rerun = text:find('RESTART:', 1, true)
  check(rerun and order(text:sub(rerun)) == 'P1 Bob, P2 Cara, P3 Dan, P4 Zed',
    'with the race before the restart, and the new order')
  check(select(2, text:gsub('The lap times are left out of this copy', '')) == 2
    and listed(text, 'LAP TIMES') == 'none', 'and says so for both')
  check(sentCopy and select(2, server():gsub('%-%-%- LAP TIMES %-%-%-', '')) == 2,
    'while the server\'s file has the laps of both')
  laps.MARKS[1].says = says
end

io.write(string.format('review_test: %d checks, %d failures\n', checks, fails))
os.exit(fails == 0 and 0 or 1)
