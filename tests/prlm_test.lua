-- Headless test for the LEAGUE MANAGER LINK (server/RaceManager/prlm.lua), run
-- against the real server plugin. Run from the repo root: lua5.3 tests/prlm_test.lua
--
-- Sessions are driven through the real handlers. Nothing reaches the network
-- or starts a process: prlm.sys stands in for os.execute, and a send is
-- answered by writing the files its curl would have left.

local connected = { [0] = 'Guest_A', [1] = 'Guest_B', [2] = 'Guest_C', [3] = 'Guest_D' }
local chat = {}
local sent = {}
local printed = {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (target, msg) chat[#chat + 1] = { target = target, msg = msg } end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    sent[#sent + 1] = { target = target, event = event, payload = payload }
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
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

local realPrint = print
print = function (...)
  local parts = {}
  for i = 1, select('#', ...) do parts[#parts + 1] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, ' ')
end

local DATA = 'Resources/Server/PhoenixRM Server/Data'
local LINK_FILE = DATA .. '/prlm.json'
local JOB = DATA .. '/prlm/job'
local OUTBOX = DATA .. '/prlm/outbox'
local REFUSED = DATA .. '/prlm/refused'
local HELD = DATA .. '/prlm/held'
os.remove(LINK_FILE)

dofile('server/RaceManager/main.lua')
local prlm = require('prlm')
local host = prlm.host

local commands = {}
prlm.sys.execute = function (cmd) commands[#commands + 1] = cmd; return true end

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end

local function read(p)
  local f = io.open(p, 'rb')
  if not f then return nil end
  local s = f:read('a')
  f:close()
  return s
end
local function write(p, s)
  local f = assert(io.open(p, 'wb'))
  f:write(s)
  f:close()
end
local function ls(dir)
  local ok, names = pcall(host.listDirectory, dir)
  local out = {}
  for _, n in ipairs(ok and names or {}) do if n:match('%.json$') then out[#out + 1] = n end end
  table.sort(out)
  return out
end
local function emptyDir(dir) for _, n in ipairs(ls(dir)) do os.remove(dir .. '/' .. n) end end

local function said(needle, target)
  for _, c in ipairs(chat) do
    if (target == nil or c.target == target) and c.msg:find(needle, 1, true) then return c.msg end
  end
  return nil
end
local function lastState(target)
  for i = #sent, 1, -1 do
    local s = sent[i]
    if s.event == 'RM_Update' and s.target == target then return s.payload end
  end
end
local function lastNotice(target)
  for i = #sent, 1, -1 do
    local s = sent[i]
    if s.event == 'RM_Notice' and s.target == target then return s.payload.sub end
  end
end
local function jsonCopies()
  local out = {}
  for _, s in ipairs(sent) do
    if s.event == 'RM_ResultsFile' and tostring(s.payload.name):match('%.json$') then
      out[#out + 1] = s
    end
  end
  return out
end

local KEY = 'prm_' .. string.rep('a1B2c3D4', 5)
local LINK = '{"schema":"prlm-link/1","site":"https://phoenixrlm.com","league":'
  .. '{"id":"league_42","name":"Prodigy Racing Association"},"label":"Thursday server","key":"'
  .. KEY .. '"}'

-- A send curl made: the files its script would have left.
local function answer(exit, http, body)
  write(JOB .. '/send.code', http or '')
  write(JOB .. '/send.resp', body or '')
  write(JOB .. '/send.done', tostring(exit) .. '\n')
  RM_PrlmTick()
end

local function lap(pid, t) RM_onLap(pid, '{"lapTime":' .. t .. '}') end

local function startQuali()
  RM_onSetQualiLimits(0, '{"laps":0,"seconds":0}')
  RM_onStartQualifying(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
end

local function startRace()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
end

-- Two home, one a lap down, one retired.
local function runRace()
  startRace()
  lap(0, 60); lap(1, 61); lap(2, 62); lap(3, 63)
  lap(0, 84.25); lap(1, 83.5)
  RM_onRetire(3)
  RM_onEndRace(0)
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
RM_onSetResultsSave(0, '{"server":true,"admins":false}')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(3, '{"password":"tuesday"}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetTotalLaps(0, '{"laps":2}')
RM_onSaveLayout(0, '{"name":"Club","width":20,"checkpoints":['
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0}]}')
RM_onLoadLayout(0, '{"name":"Club"}')
host.CFG.onlineFeatures = false
emptyDir(OUTBOX)
emptyDir(REFUSED)
emptyDir(HELD)

-- ---------------------------------------------------------------------------
-- 1. Nothing global at file scope
-- ---------------------------------------------------------------------------
do
  local env = setmetatable({}, { __index = _G })
  local chunk = assert(loadfile('server/RaceManager/prlm.lua', 't', env))
  chunk()
  local leaked = {}
  for k in pairs(env) do leaked[#leaked + 1] = k end
  check(#leaked == 0, 'prlm.lua defines no globals when BeamMP runs it on its own (found: '
    .. table.concat(leaked, ', ') .. ')')
  check(type(RM_onPrlmTest) == 'function' and type(RM_PrlmTick) == 'function',
    'and main.lua installed the handlers through init')
end

-- ---------------------------------------------------------------------------
-- 2. The site and the key
-- ---------------------------------------------------------------------------
check(prlm.checkSite('https://phoenixrlm.com') == 'https://phoenixrlm.com', 'the site is taken')
check(prlm.checkSite('https://PRA.phoenixrlm.com/') == 'https://pra.phoenixrlm.com',
  'a league subdomain, lowered, without its slash')
check(prlm.checkSite('http://localhost:3000') == 'http://localhost:3000', 'a PRLM on this machine')
for _, bad in ipairs({ 'http://phoenixrlm.com', 'https://phoenixrlm.com/x', 'https://localhost',
    'https://evil.com"\nurl = "x', 'https://a..b', 'ftp://x.com', 'https://x.com:99999999', '', 42 }) do
  check(prlm.checkSite(bad) == nil, 'refused site: ' .. tostring(bad):gsub('\n', '\\n'))
end
check(prlm.checkKey(KEY), 'a key of the shape PRLM makes')
for _, bad in ipairs({ 'prm_short', 'xyz_' .. string.rep('a', 40), KEY .. '"', KEY .. '\nheader = x',
    'prm_' .. string.rep('a', 80), 7 }) do
  check(not prlm.checkKey(bad), 'refused key: ' .. tostring(bad):gsub('\n', '\\n'))
end

-- ---------------------------------------------------------------------------
-- 3. Not linked: no trace of it anywhere
-- ---------------------------------------------------------------------------
RM_onRequestState(0)
check(lastState(0).prmLeague == nil, 'an unlinked server sends the admin no League Manager row')
sent, chat = {}, {}
runRace()
check(#jsonCopies() == 0, 'no JSON goes to anyone')
local txt = host.race.lastResults and host.race.lastResults.path
check(txt and read(txt) ~= nil, 'the text results are on the server as before')
check(txt and read((txt:gsub('%.txt$', '.json'))) == nil, 'and no JSON beside them')
check(#ls(OUTBOX) == 0 and #commands == 0, 'nothing queued, nothing started')

-- ---------------------------------------------------------------------------
-- 4. A file that is not a link
-- ---------------------------------------------------------------------------
write(LINK_FILE, '{"schema":"prlm-link/1","site":"https://phoenixrlm.com","league":{"id":"x"},'
  .. '"key":"nope"}')
RM_onRequestState(0)
local st = lastState(0).prmLeague
check(st and st.error and st.error:find('not a League Manager link key', 1, true),
  'a broken link file shows the admin why')
sent = {}
runRace()
check(#jsonCopies() == 0 and #ls(OUTBOX) == 0, 'and nothing is built or sent')
write(LINK_FILE, '{"schema":"prlm-link/2","site":"https://phoenixrlm.com","league":{"id":"x"},'
  .. '"key":"' .. KEY .. '"}')
RM_onRequestState(0)
check((lastState(0).prmLeague.error or ''):find('newer League Manager', 1, true),
  'a link file from a newer League Manager says to update')

-- ---------------------------------------------------------------------------
-- 5. Linked, on a host that keeps the server offline
-- ---------------------------------------------------------------------------
write(LINK_FILE, LINK)
RM_onRequestState(0)
st = lastState(0).prmLeague
check(st and st.league == 'Prodigy Racing Association' and st.label == 'Thursday server'
  and st.online == false and st.hint == '\u{2026}' .. KEY:sub(-4), 'the admin sees the league it is linked to')
check(st.canTest == false, 'no Test while the server does not go online')
RM_onRequestState(1)
check(lastState(1).prmLeague == nil, 'a driver who is not an admin is sent nothing about it')
RM_onRequestState(3)
check(lastState(3).prmLeague and lastState(3).prmLeague.canTest == false,
  'a moderator sees the row, without Test')

sent, chat = {}, {}
startQuali()
lap(0, 70); lap(1, 71)
lap(0, 59.5); lap(1, 60.25)
RM_onEndRace(0)
runRace()
txt = host.race.lastResults.path
local beside = read((txt:gsub('%.txt$', '.json')))
check(beside ~= nil, 'the JSON is written beside the text results')
local doc = beside and host.jsonParse(beside) or {}
check(doc.schema == 'prm-results/1' and doc.generator and doc.generator.name == 'Phoenix Race Manager',
  'it says what it is and what made it')
check(doc.layout and doc.layout.name == 'Club' and doc.map == 'gridmap_v2', 'the track and map')
check(doc.results_file == host.race.lastResults.name, 'and the text file it goes with')
local sessions = doc.sessions or {}
check(#sessions == 2 and sessions[1].kind == 'qualifying' and sessions[2].kind == 'race',
  'qualifying rides with the race it set the grid for')
local q = sessions[1] or { rows = {} }
check(q.rows[1] and q.rows[1].driver.name == 'Guest_A' and q.rows[1].best_lap_ms == 59500,
  'pole and the lap, in milliseconds')
local r = sessions[2] or { rows = {} }
check(#r.rows == 4, 'every driver who raced')
local byName = {}
for _, row in ipairs(r.rows) do byName[row.driver.name] = row end
local A = host.players[0]
check(byName.Guest_A and byName.Guest_A.pos == 1 and byName.Guest_A.status == 'finished'
  and byName.Guest_A.race_time_ms == math.floor(A.finishTime * 1000 + 0.5) and byName.Guest_A.laps == 2,
  'the winner: finished, two laps, the time in milliseconds')
check(byName.Guest_A and byName.Guest_A.best_lap_ms == math.floor(A.raceBest * 1000 + 0.5)
  and byName.Guest_A.start == A.gridPos, 'with the best lap and the grid slot')
check(byName.Guest_C and byName.Guest_C.status == 'finished' and byName.Guest_C.laps_down == 1,
  'a car home a lap down')
check(byName.Guest_D and byName.Guest_D.status == 'dnf' and byName.Guest_D.reason,
  'a retirement is a DNF, with its reason')
check(r.distance and r.distance.laps == 2, 'the distance')
check(r.awards and r.awards.fastest_lap and r.awards.fastest_lap.lap_ms == 83500
  and r.awards.fastest_lap.driver.name == 'Guest_B', 'and the fastest lap')
local copies = jsonCopies()
check(#copies == 4 - 2 and copies[1].payload.name:match('^results_[%d_%-]+%.json$'),
  'offline, the JSON goes to each logged-in admin\'s PC for the feed page to send')
check(#ls(OUTBOX) == 0 and #commands == 0, 'and the server sends nothing itself')

-- ---------------------------------------------------------------------------
-- 5b. Every lap (laps.lua), and a file they make too big
-- ---------------------------------------------------------------------------
check(q.rows[1] and #q.rows[1].lap_times_ms == 1 and q.rows[1].lap_times_ms[1] == 59500
  and q.rows[1].lap_marks[1] == '' and q.rows[1].lap_places == nil,
  'qualifying has its timed laps, and no places')
local function drive(seconds) for _ = 1, seconds * 10 do RM_Tick() end end
local function lapsOf(text, name)
  local d = text and host.jsonParse(text) or {}
  local s = d.sessions and d.sessions[#d.sessions] or { rows = {} }
  for _, row in ipairs(s.rows) do if row.driver.name == name then return row, d end end
  return {}, d
end
startRace()
drive(61); lap(0, 60); lap(1, 61); lap(2, 61)
drive(60); lap(1, 60); lap(0, 60)
drive(62); lap(2, 62)
RM_onEndRace(0)
beside = read((host.race.lastResults.path:gsub('%.txt$', '.json')))
local b = lapsOf(beside, 'Guest_B')
check(#b.lap_times_ms == 2 and b.lap_times_ms[1] == 61000 and b.lap_times_ms[2] == 60000,
  'each lap in milliseconds, the first with the time the server measured')
check(b.lap_marks[1] == 's' and b.lap_marks[2] == '', 'what was on it')
check(b.lap_places[1] == 2 and b.lap_places[2] == 1, 'the place at the end of it')
check(b.clean_laps == 1 and b.avg_lap_ms == 60000 and b.spread_ms == nil, 'and what the clean ones come to')
check(lapsOf(beside, 'Guest_D').lap_times_ms == nil, 'a driver with no lap has no list')

-- 40,000 laps: over what an admin's copy may be, and what PRLM takes.
local real = host.race.lapsLeague
host.race.lapsLeague = function ()
  local t = {}
  for i = 1, 40000 do t[i] = 60000 end
  return { lap_times_ms = t, lap_marks = {}, clean_laps = 5 }
end
sent = {}
runRace()
local whole, all = lapsOf(read((host.race.lastResults.path:gsub('%.txt$', '.json'))), 'Guest_A')
check(#whole.lap_times_ms == 40000 and all.laps_trimmed == nil, 'too many laps: the server\'s file has them')
local short, cut = lapsOf(jsonCopies()[1] and jsonCopies()[1].payload.text, 'Guest_A')
check(short.lap_times_ms == nil and short.pos == 1 and short.clean_laps == 5 and cut.laps_trimmed == true,
  'an admin\'s copy goes without, and says so')
host.CFG.onlineFeatures = true
runRace()
short, cut = lapsOf(read(OUTBOX .. '/' .. (ls(OUTBOX)[1] or '')), 'Guest_A')
check(short.lap_times_ms == nil and short.pos == 1 and cut.laps_trimmed == true, 'and so does the one that is sent')
host.race.lapsLeague = real
host.CFG.onlineFeatures = false
emptyDir(OUTBOX)

-- ---------------------------------------------------------------------------
-- 6. Linked and online: the outbox, and what PRLM answers
-- ---------------------------------------------------------------------------
host.CFG.onlineFeatures = true
RM_onSetResultsSave(0, '{"server":false,"admins":false}')
sent, chat, commands = {}, {}, {}
runRace()
check(#ls(OUTBOX) == 1, 'online, the results go into the outbox')
check(#jsonCopies() == 0, 'and not to the admins\' PCs, which Save results did not ask for')
RM_PrlmTick()
check(#commands == 1 and prlm.job and prlm.job.kind == 'send', 'the tick starts curl')
local cfg = read(JOB .. '/send.cfg') or ''
check(cfg:find('url = "https://phoenixrlm.com/api/v1/prm/submissions"', 1, true)
  and cfg:find('Authorization: Bearer ' .. KEY, 1, true), 'the address and the key are in its config file')
check(not commands[1]:find(KEY, 1, true), 'and never on its command line')
local script = read(JOB .. '/send.sh') or read(JOB .. '/send.cmd') or ''
check(script:find('--data-binary @payload.json', 1, true) and not script:find(KEY, 1, true),
  'the script posts the payload file')
check(read(JOB .. '/payload.json') == read(OUTBOX .. '/' .. (ls(OUTBOX)[1] or '')), 'which is the outbox file')
answer(0, '201', '{"id":"sub_1","review_url":"https:\\/\\/phoenixrlm.com\\/league\\/x\\/prm\\/sub_1"}')
check(#ls(OUTBOX) == 0, 'a 201 empties the outbox')
check(said('review them at https://phoenixrlm.com/league/x/prm/sub_1'),
  'and the admins are told where to review them')
check(read(JOB .. '/send.cfg') == nil, 'the key is not left on disk')
RM_onRequestState(0)
st = lastState(0).prmLeague
check(st.last and st.last.ok and st.last.what == 'race results' and st.online == true
  and st.canTest == true, 'the row says what went last')

-- A review link on some other site is not passed on.
chat = {}
runRace(); RM_PrlmTick()
answer(0, '201', '{"id":"sub_2","review_url":"https://evil.example/phish"}')
check(said('sent to Prodigy Racing Association.') and not said('evil'), 'a foreign link is dropped')

-- PRLM down: tried again later, then left waiting for Retry.
chat = {}
runRace(); RM_PrlmTick()
answer(0, '503', '{"error":"maintenance"}')
check(#ls(OUTBOX) == 1 and prlm.job == nil, 'a 503 keeps the file')
RM_PrlmTick()
check(prlm.job == nil, 'and waits before trying again')
local name = ls(OUTBOX)[1]
prlm.tries[name].notBefore = 0
RM_PrlmTick()
check(prlm.job ~= nil, 'then tries again')
answer(7, '', '')
prlm.tries[name].notBefore = 0
RM_PrlmTick(); answer(7, '', '')
check(prlm.stalled and #ls(OUTBOX) == 1 and said('Retry is on the Admin tab'),
  'after three tries it waits on the server, and the admins are told')
RM_onRequestState(0)
check(lastState(0).prmLeague.stalled == true, 'the row offers Retry')
RM_onPrlmRetry(1)
check(prlm.stalled, 'a driver cannot Retry')
RM_onPrlmRetry(3)
check(not prlm.stalled, 'a moderator can')
RM_PrlmTick()
answer(0, '201', '{"id":"sub_3"}')
check(#ls(OUTBOX) == 0, 'and the waiting results go')

-- A revoked key: kept, not retried forever.
chat = {}
runRace(); RM_PrlmTick()
answer(0, '401', '{"error":"revoked"}')
check(prlm.stalled and #ls(OUTBOX) == 1 and said('Make a new link file'),
  'a refused key stops the outbox and says what to do')
emptyDir(OUTBOX); prlm.stalled = false; prlm.tries = {}

-- Refused for good: kept for Smart Import, never sent again.
chat = {}
runRace(); RM_PrlmTick()
answer(0, '413', '{"error":"too large"}')
check(#ls(OUTBOX) == 0 and #ls(REFUSED) == 1 and said('Data/prlm/refused'),
  'a 413 moves the file to refused/ and says so')
RM_onRequestState(0)
check(lastState(0).prmLeague.refused == 1, 'the row counts it')
emptyDir(REFUSED)

-- ---------------------------------------------------------------------------
-- 7. Test: the admin tier's
-- ---------------------------------------------------------------------------
RM_onPrlmTest(3)
check(prlm.pingWanted == nil, 'a moderator cannot Test')
RM_onPrlmTest(0)
RM_PrlmTick()
check(prlm.job and prlm.job.kind == 'ping', 'Test asks the League Manager')
check((read(JOB .. '/send.cfg') or ''):find('/api/v1/prm/ping', 1, true), 'at its ping address')
check(not (read(JOB .. '/send.sh') or read(JOB .. '/send.cmd') or ''):find('data-binary', 1, true),
  'with nothing posted')
answer(0, '200', '{"league":{"id":"league_42","name":"Prodigy Racing Association"}}')
check((lastNotice(0) or ''):find('Linked to Prodigy Racing Association', 1, true),
  'and tells the admin which league answered')
RM_onRequestState(0)
check(lastState(0).prmLeague.checked.ok == true, 'the row shows it')

-- Load tonight's race: results then name it.
RM_onPrlmTonight(3)
check(prlm.tonightWanted == nil, 'a moderator cannot load tonight\'s race')
RM_onPrlmTonight(0)
RM_PrlmTick()
check(prlm.job and prlm.job.kind == 'tonight', 'Load tonight\'s race asks the League Manager')
check((read(JOB .. '/send.cfg') or ''):find('/api/v1/prm/tonight', 1, true), 'at its tonight address')
check(not (read(JOB .. '/send.sh') or read(JOB .. '/send.cmd') or ''):find('data-binary', 1, true),
  'with nothing posted')
answer(0, '200', '{"race":{"id":"../evil","name":"X"},"entries":[]}')
check(prlm.tonight == nil and (lastNotice(0) or ''):find('oddly', 1, true), 'an odd race id is refused')
RM_onPrlmTonight(0); RM_PrlmTick()
answer(0, '200', '{"race":null,"entries":[]}')
check(prlm.tonight == nil and (lastNotice(0) or ''):find('no BeamNG race', 1, true), 'no race coming up, said so')
RM_onPrlmTonight(0); RM_PrlmTick()
answer(0, '200', '{"race":{"id":"race_77","name":"Round 5","track":"Gridmap Club","date":"2026-12-14",'
  .. '"season":"Beam Cup S1","heat_format":false},"entries":[{"name":"Guest_A"},{"name":"Guest_B"}]}')
check((lastNotice(0) or ''):find('Round 5', 1, true), 'the admin is told which race results will go to')
RM_onRequestState(0)
local tn = lastState(0).prmLeague.tonight or {}
check(tn.name == 'Round 5' and tn.track == 'Gridmap Club' and tn.entered == 2 and tn.season == 'Beam Cup S1',
  'the row shows tonight\'s race')
check(prlm.tonightId() == 'race_77', 'and results will name it')
local loadedAt = prlm.tonight.at
prlm.tonight.at = os.time() - 19 * 3600
check(prlm.tonightId() == nil, 'a race loaded yesterday no longer tags results')
prlm.tonight.at = loadedAt

-- ---------------------------------------------------------------------------
-- 8. A restart: the stopped race sends nothing; the rerun is marked
-- ---------------------------------------------------------------------------
RM_onSetResultsSave(0, '{"server":true,"admins":false}')
emptyDir(OUTBOX)
startRace()
lap(0, 60); lap(1, 61)
RM_onRestartFromGrid(0)
check(#ls(OUTBOX) == 0, 'a race stopped to be run again sends nothing')
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
lap(0, 60); lap(1, 61); lap(2, 62); lap(3, 63)
lap(0, 84.25); lap(1, 83.5)
RM_onEndRace(0)
local files = ls(OUTBOX)
local rerun = files[1] and host.jsonParse(read(OUTBOX .. '/' .. files[1]) or '{}') or {}
local last = rerun.sessions and rerun.sessions[#rerun.sessions] or {}
check(#files == 1 and last.restart == true, 'the rerun goes once, marked as a restart')
check(last.rows and #last.rows[1].lap_times_ms == 2, 'with its own laps, not the stopped race\'s')
check(rerun.prlm_race_id == 'race_77', 'and names tonight\'s race')
RM_onPrlmTonightClear(3)
check(prlm.tonight ~= nil, 'a moderator cannot clear it')
RM_onPrlmTonightClear(0)
check(prlm.tonight == nil and prlm.tonightId() == nil, 'Clear sends results without a race')
emptyDir(OUTBOX)

-- ---------------------------------------------------------------------------
-- 9. Results that change after the race (review.lua): sent once they are final
-- ---------------------------------------------------------------------------
do
  local function steward(pid, action, extra)
    RM_onSteward(0, string.format('{"pid":%d,"action":"%s"%s}', pid, action, extra or ''))
  end
  local function only(dir)
    local names = ls(dir)
    return names[1], host.jsonParse(names[1] and read(dir .. '/' .. names[1]) or '{}'), #names
  end
  local function winner(doc)
    local s = doc.sessions and doc.sessions[#doc.sessions]
    return s and s.rows[1].driver.name, s
  end
  RM_onSetResultsSave(0, '{"server":true,"admins":true}')
  RM_onSetReviewRule(0, '{"key":"reviewMinutes","value":10}')
  prlm.tonight = { id = 'race_77', name = 'Round 5', at = os.time() }
  -- An account is read off the connection, so it has to be kept with the race.
  host.players[1].account = nil
  MP.GetPlayerIdentifiers = function (pid) return { beammp = tostring(9000 + pid) } end

  sent = {}
  runRace()
  local name, doc, n = only(HELD)
  check(n == 1 and #ls(OUTBOX) == 0, 'provisional results wait on the server')
  check(#jsonCopies() == 0, 'and no admin\'s PC gets the .json, which its feed page could send')
  check(winner(doc) == 'Guest_A' and doc.provisional == true, 'marked provisional')
  local beside = host.race.lastResults.path:gsub('%.txt$', '.json')
  check((host.jsonParse(read(beside) or '{}')).provisional == true, 'as is the one beside the text results')
  local ended = doc.ended_at

  steward(0, 'time', ',"seconds":60')
  name, doc, n = only(HELD)
  check(n == 1 and winner(doc) == 'Guest_B' and #ls(OUTBOX) == 0, 'a ruling changes the one that waits')

  prlm.tonight = { id = 'race_78', name = 'Round 6', at = os.time() }
  local realTime = os.time
  os.time = function (t) return t and realTime(t) or realTime() + 300 end
  connected[1] = nil
  RM_onPlayerDisconnect(1)
  RM_onReviewOp(0, '{"op":"final"}')
  check(#ls(HELD) == 0, 'final, nothing waits any more')
  local waited = name
  name, doc, n = only(OUTBOX)
  local first, session = winner(doc)
  check(n == 1 and name:find(waited, 1, true) and first == 'Guest_B', 'and it goes to the outbox, once')
  check(doc.provisional == nil and session.name == 'Race', 'as an ordinary race')
  check(doc.prlm_race_id == 'race_77', 'for the race that was loaded when it was run')
  check(doc.ended_at == ended, 'ended when it ended, not when it was made final')
  os.time = realTime
  check(session.rows[1].driver.beammp_id == '9001', 'with the account of a driver who has left')
  check(#jsonCopies() == 2 and jsonCopies()[1].payload.name == waited, 'and to both admins\' PCs')
  check((host.jsonParse(read(beside) or '{}')).provisional == nil, 'the one beside the text results is final too')
  emptyDir(OUTBOX)

  -- Every send is a new entry in the League Manager's inbox, so a correction
  -- says so, in a file of its own.
  sent = {}
  steward(0, 'time', ',"seconds":-60')
  steward(1, 'time', ',"seconds":3')
  name, doc, n = only(HELD)
  check(n == 1 and #ls(OUTBOX) == 0 and name == 'corrected_' .. waited, 'a ruling after that waits for the next')
  connected[1] = 'Guest_B'
  RM_onPlayerJoin(1)
  RM_onGenerateGrid(0)
  name, doc, n = only(OUTBOX)
  first, session = winner(doc)
  check(n == 1 and #ls(HELD) == 0 and name:find('corrected_' .. waited, 1, true), 'and goes when the race is closed')
  check(first == 'Guest_A' and session.name == 'Race (corrected)' and doc.corrected == 1, 'named as corrected')
  check(#jsonCopies() == 2 and jsonCopies()[1].payload.name == 'corrected_' .. waited, 'to the admins\' PCs as well')
  RM_PrlmTick()
  check(prlm.job and prlm.job.what == 'corrected race results', 'and in what the admins are told')
  answer(0, '201', '{"id":"sub_9"}')
  RM_onEndRace(0)
  emptyDir(OUTBOX)

  -- The server went down in between: what waited goes at the next start.
  host.makeDirectory(HELD)
  write(HELD .. '/results_2026-01-01_20-00-00.json', '{"kept":1}')
  prlm.warm()
  name, doc, n = only(OUTBOX)
  check(n == 1 and doc.kept == 1 and #ls(HELD) == 0, 'results a restart cut off are sent at boot, as they stood')
  emptyDir(OUTBOX)
  -- One that cannot send keeps them, and says where.
  host.CFG.onlineFeatures = false
  write(HELD .. '/results_2026-01-01_20-00-00.json', '{"kept":1}')
  printed = {}
  prlm.warm()
  local told = false
  for _, l in ipairs(printed) do told = told or l:find('results_2026-01-01_20-00-00.json was not sent', 1, true) ~= nil end
  check(#ls(HELD) == 1 and told, 'on a server that does not send, they stay, and the console says where')
  runRace()
  steward(1, 'time', ',"seconds":3')
  check(#ls(HELD) == 2, 'the next race does not write over them')
  RM_onReviewOp(0, '{"op":"final"}')
  check(#ls(HELD) == 1 and read(HELD .. '/results_2026-01-01_20-00-00.json') == '{"kept":1}', 'nor take them away')
  host.CFG.onlineFeatures = true
  emptyDir(HELD)
  emptyDir(OUTBOX)
  RM_onSetReviewRule(0, '{"key":"reviewMinutes","value":0}')
  prlm.tonight = nil
end

-- ---------------------------------------------------------------------------
-- 10. Derby and drag builders
-- ---------------------------------------------------------------------------
do
  local d = prlm.build.derby({ list = {
    { id = 0, name = 'Guest_A', status = 'winner' },
    { id = 1, name = 'Guest_B', status = 'eliminated', elimTime = 95.5, reason = 'Wrecked' },
  }, duration = 120, arena = 'Dirt Bowl' })[1]
  check(d.kind == 'derby' and d.rows[1].result == 'winner' and d.rows[2].result == 'eliminated'
    and d.rows[2].out_at_ms == 95500 and d.duration_ms == 120000, 'a derby: survival order and when each went out')
  local g = prlm.build.drag({ list = {
    { pos = 1, name = 'Guest_A', wins = 3, losses = 0, bestET = 9.876, bestRT = 0.512, bestSpeed = 141.27 },
    { pos = 2, name = 'Guest_B', wins = 2, losses = 1 },
  }, classified = { { name = 'Guest_A', id = 0 }, { name = 'Guest_B', id = 1 } },
    format = 'single', entrants = 2 })[1]
  check(g.kind == 'drag' and g.rows[1].best_et_ms == 9876 and g.rows[1].best_speed_mph == 141.3
    and g.rows[2].wins == 2 and g.format == 'single', 'a drag ladder: places, wins and best passes')
end

-- ---------------------------------------------------------------------------
-- 11. Boot: a week-old file is dropped; a fresh one is sent
-- ---------------------------------------------------------------------------
host.makeDirectory(OUTBOX)
write(OUTBOX .. '/' .. (os.time() - 8 * 86400) .. '_001_old.json', '{}')
write(OUTBOX .. '/' .. os.time() .. '_002_new.json', '{}')
prlm.warm()
local left = ls(OUTBOX)
check(#left == 1 and left[1]:find('_new', 1, true), 'warm drops what waited a week and keeps the rest')
check(prlm.ticking, 'and starts sending what waited over the restart')
emptyDir(OUTBOX)

-- ---------------------------------------------------------------------------
-- 12. The key never leaves the server
-- ---------------------------------------------------------------------------
local function leaks(v, seen)
  if type(v) == 'string' then return v:find(KEY, 1, true) ~= nil end
  if type(v) ~= 'table' then return false end
  seen = seen or {}
  if seen[v] then return false end
  seen[v] = true
  for k, x in pairs(v) do if leaks(k, seen) or leaks(x, seen) then return true end end
  return false
end
local leaked = false
for _, s in ipairs(sent) do if leaks(s.payload) then leaked = true end end
for _, c in ipairs(chat) do if c.msg:find(KEY, 1, true) then leaked = true end end
for _, p in ipairs(printed) do if p:find(KEY, 1, true) then leaked = true end end
check(not leaked, 'the key is in no client event, chat line or log line')

-- ---------------------------------------------------------------------------
-- 13. Unlinked again: the row goes
-- ---------------------------------------------------------------------------
os.remove(LINK_FILE)
RM_onRequestState(0)
check(lastState(0).prmLeague == nil, 'deleting the link file takes the row away')

os.remove(LINK_FILE)
emptyDir(OUTBOX)
print = realPrint
print(string.format('prlm_test: %d checks, %d failed', checks, fails))
if fails > 0 then os.exit(1) end
