-- Headless test for the DISCORD add-on (server/RaceManager/discord.lua), run
-- against the real server plugin. Run from the repo root: lua5.3 tests/discord_test.lua
--
-- Sessions are driven through the real handlers. Nothing reaches the network
-- or starts a process: discord.sys stands in for os.execute, and a post is
-- answered by writing the files its curl would have left.

local connected = { [0] = 'Guest_A', [1] = 'Guest_B', [2] = 'Guest_C', [3] = 'Guest_D' }
local chat = {}          -- { target, msg }
local sent = {}          -- every TriggerClientEvent, { target, event, payload }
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
local CFG_FILE = DATA .. '/discord.json'
local JOB = DATA .. '/discord'
os.remove(CFG_FILE)

dofile('server/RaceManager/main.lua')
local discord = require('discord')
local host = discord.host

local commands = {}
discord.sys.execute = function (cmd) commands[#commands + 1] = cmd; return true end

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

local function said(needle, target)
  for _, c in ipairs(chat) do
    if (target == nil or c.target == target) and c.msg:find(needle, 1, true) then return true end
  end
  return false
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

local TOKEN = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-tokenTOKENtoken'
local HOOK = 'https://discord.com/api/webhooks/112233445566778899/' .. TOKEN

-- A post curl has sent: the files its script would have left.
local function answer(exit, http, body)
  write(JOB .. '/post.code', http or '')
  write(JOB .. '/post.resp', body or '')
  write(JOB .. '/post.done', tostring(exit) .. '\n')
  RM_DiscordTick()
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
-- Save results as shipped: both off. Set here, since another suite's
-- config.json may still be on disk.
RM_onSetResultsSave(0, '{"server":false,"admins":false}')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(3, '{"password":"tuesday"}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetTotalLaps(0, '{"laps":2}')
RM_onSaveLayout(0, '{"name":"Club","width":20,"checkpoints":['
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0}]}')
RM_onLoadLayout(0, '{"name":"Club"}')

-- ---------------------------------------------------------------------------
-- 1. Nothing global at file scope
-- ---------------------------------------------------------------------------
do
  local env = setmetatable({}, { __index = _G })
  local chunk = assert(loadfile('server/RaceManager/discord.lua', 't', env))
  chunk()
  local leaked = {}
  for k in pairs(env) do leaked[#leaked + 1] = k end
  check(#leaked == 0, 'discord.lua defines no globals when BeamMP runs it on its own (found: '
    .. table.concat(leaked, ', ') .. ')')
  check(type(RM_onDiscordSet) == 'function' and type(RM_DiscordTick) == 'function',
    'and main.lua installed the handlers through init')
end

-- ---------------------------------------------------------------------------
-- 2. The webhook URL
-- ---------------------------------------------------------------------------
check(discord.checkWebhook(HOOK) == HOOK, 'a copied webhook URL is accepted as it is')
check(discord.checkWebhook('  ' .. HOOK .. '\n') == HOOK, 'pasted with spaces round it')
check(discord.checkWebhook('https://discordapp.com/api/webhooks/1/' .. TOKEN)
    and discord.checkWebhook('https://canary.discord.com/api/webhooks/1/' .. TOKEN)
    and discord.checkWebhook('https://ptb.discord.com/api/v10/webhooks/1/' .. TOKEN),
  'the other Discord hosts, and a versioned API path')
check(discord.checkWebhook(HOOK .. '?thread_id=998877') == HOOK .. '?thread_id=998877',
  'a thread id is kept')
check(discord.checkWebhook('https://ptb.discord.com/api/v10/webhooks/1/' .. TOKEN)
  == 'https://ptb.discord.com/api/webhooks/1/' .. TOKEN, 'and the URL is rebuilt from its parts')
for _, bad in ipairs({
  'http://discord.com/api/webhooks/1/' .. TOKEN,
  'https://discord.com.evil.net/api/webhooks/1/' .. TOKEN,
  'https://evil.net/api/webhooks/1/' .. TOKEN,
  'https://discord.com/api/webhooks/abc/' .. TOKEN,
  'https://discord.com/api/webhooks/1/short',
  'https://discord.com/api/webhooks/1/' .. TOKEN .. '/extra',
  'https://discord.com/api/webhooks/1/' .. TOKEN .. '?wait=true',
  'https://discord.com/api/webhooks/1/' .. TOKEN .. '"&calc',
  'https://discord.com/api/webhooks/1/' .. TOKEN .. ' $(reboot)',
  'https://discord.com/api/webhooks/1/' .. TOKEN .. '\nurl = "http://x"',
  'https://discord.com/api/webhooks/1/' .. TOKEN .. '?thread_id=1;x',
  '', 42,
}) do
  check(discord.checkWebhook(bad) == nil, 'refused: ' .. tostring(bad):gsub('\n', '\\n'))
end
check(discord.hint(HOOK) == '\u{2026}8899' and not discord.hint(HOOK):find(TOKEN, 1, true),
  'the hint is the end of the id, never the token')

-- ---------------------------------------------------------------------------
-- 3. Off until a webhook is set
-- ---------------------------------------------------------------------------
RM_onRequestState(0)
local st = lastState(0).prmDiscord
check(st and st.configured == false and st.canEdit == true, 'an admin sees the row, not configured')
check(st.post.race == true and st.post.quali == false and st.post.derby and st.post.drag
  and st.attach == true, 'races, derbies and drag on, qualifying off, file attached')
RM_onRequestState(1)
check(lastState(1).prmDiscord == nil, 'a driver who is not an admin is sent nothing about it')

chat = {}
runRace()
check(#discord.queue == 0 and discord.job == nil, 'with no webhook a race queues nothing')
RM_DiscordTick()
check(#commands == 0, 'and nothing is started')
local function warnedUnsaved()
  for _, c in ipairs(chat) do
    if c.msg:find('were not saved anywhere', 1, true) then return true end
  end
  return false
end
check(warnedUnsaved(), 'not posted and Save results off as shipped: the admins are told')

-- ---------------------------------------------------------------------------
-- 3b. Off unless the owner turned onlineFeatures on
-- ---------------------------------------------------------------------------
-- A game host cut a server off the internet after it fetched on its own, so a
-- webhook set by hand still posts nothing until config.json says so.
do
  -- As shipped. Set here, since another suite's config.json may still be on disk.
  local CFG = host.CFG
  CFG.onlineFeatures = false
  local handSet = '{"webhook":"' .. HOOK .. '"}'
  write(CFG_FILE, handSet)
  chat = {}
  runRace()
  RM_DiscordTick()
  check(#discord.queue == 0 and discord.job == nil and #commands == 0,
    'a webhook set by hand posts nothing, and nothing is started')
  local line
  for _, c in ipairs(chat) do
    if c.msg:find('were not saved anywhere', 1, true) then line = c.msg end
  end
  check(line ~= nil and not line:find('Discord', 1, true),
    'the admins are told the results were kept nowhere, without pointing them at Discord')
  RM_onDiscordSet(0, '{"clear":true}')
  check(read(CFG_FILE) == handSet and (lastNotice(0) or ''):find('onlineFeatures', 1, true),
    'the panel cannot change it, and the admin is told why')
  RM_onDiscordTest(0)
  check(#discord.queue == 0 and #commands == 0, 'nor send a test')
  RM_onRequestState(0)
  check(lastState(0).prmDiscord.online == false, 'the panel shows Discord off')
  os.remove(CFG_FILE)
  CFG.onlineFeatures = true
end

-- ---------------------------------------------------------------------------
-- 4. Setting the webhook: the admin tier's
-- ---------------------------------------------------------------------------
RM_onDiscordSet(3, '{"webhook":"' .. HOOK .. '"}')
check(read(CFG_FILE) == nil, 'a moderator cannot set it')
RM_onDiscordSet(1, '{"webhook":"' .. HOOK .. '"}')
check(read(CFG_FILE) == nil, 'nor a driver')
RM_onDiscordSet(0, '{"webhook":"https://example.com/hook"}')
check(read(CFG_FILE) == nil and (lastNotice(0) or ''):find('not a Discord webhook', 1, true),
  'something else is refused, and the admin is told why')
RM_onDiscordSet(0, '{"webhook":"' .. HOOK .. '"}')
local saved = host.jsonParse(read(CFG_FILE) or '{}')
check(saved.webhook == HOOK and saved.post.race == true and saved.attach == true
  and saved.useWebhookName == false, 'saved to Data/discord.json with the defaults')
st = lastState(0).prmDiscord
check(st.configured and st.hint == '\u{2026}8899', 'the panel shows it set')
st = lastState(3).prmDiscord
check(st and st.configured and st.canEdit == false, 'a moderator sees it, and cannot change it')

-- ---------------------------------------------------------------------------
-- 5. A race posts its results
-- ---------------------------------------------------------------------------
connected[2] = 'Bob *the* `Hammer` @everyone'
RM_onPlayerJoin(2)
chat = {}
runRace()
check(#discord.queue == 1 and #commands == 0, 'the post is queued, not sent inside finishSession')
RM_DiscordTick()
check(discord.job ~= nil and #commands == 1, 'the tick starts curl')
local cmd = commands[1] or ''
check(not cmd:find(TOKEN, 1, true), 'the token is not on the command line')
local cfgText = read(JOB .. '/post.cfg') or ''
check(cfgText == 'url = "' .. HOOK .. '?wait=true"\n', 'curl reads the URL from its config file')
local script = read(JOB .. '/post.cmd') or read(JOB .. '/post.sh') or ''
check(script:find('-K post.cfg', 1, true) and not script:find(TOKEN, 1, true),
  'the script names the config file, not the URL')
check(script:find('payload_json=<payload.json', 1, true) and script:find('files[0]=@results_', 1, true),
  'the payload and the results file go as form fields')

local body = host.jsonParse(read(JOB .. '/payload.json') or '{}')
local e = body.embeds and body.embeds[1] or {}
check(e.title == 'Race results', 'titled Race results')
check(type(body.allowed_mentions) == 'table' and #body.allowed_mentions.parse == 0
  and (read(JOB .. '/payload.json') or ''):find('"parse": []', 1, true),
  'no name can ping anybody')
check(body.username == 'Phoenix Race Manager'
  and body.avatar_url == 'https://phoenixracemanager.com/favicon.png',
  'posted under PRM\'s name and logo, not the webhook\'s')
check(body.attachments and body.attachments[1].id == 0
  and body.attachments[1].filename:match('^results_.*%.txt$'), 'the results file is attached')
local attached = body.attachments and read(JOB .. '/' .. body.attachments[1].filename) or ''
check(attached:find('SESSION RESULTS', 1, true), 'and it is the results file')
-- Save results is off as shipped, so that file was never on the server's disk:
-- the session handed its text over. Posted, so the results were kept somewhere.
check(not warnedUnsaved(), 'posted to Discord, so no admin is told the results were saved nowhere')
local desc = e.description or ''
check(desc:find('**Club** on', 1, true) and desc:find('2 laps', 1, true)
  and desc:find('4 drivers', 1, true), 'the track, the distance and the field')
check(desc:find('\nP1   Guest_A', 1, true) and desc:find('\nP2   Guest_B', 1, true),
  'the finishing order in a table')
check(desc:find('+1 lap', 1, true), 'a car a lap down says so')
check(not desc:find('Cut', 1, true), 'no lap was cut, so there is no Cut column')
check(desc:find('DNF  Guest_D', 1, true), 'a retirement is a DNF')
local block = desc:match('```\n(.-)\n```') or ''
check(not block:find('`', 1, true) and block:find("Bob *the* 'Hammer\u{2026}", 1, true),
  'a backtick in a name cannot end the table, and a long name is cut to its column')
local fields = {}
for _, f in ipairs(e.fields or {}) do fields[f.name] = f.value end
check(fields.Winner == 'Guest\\_A', 'the winner, markdown escaped')
check(fields['Fastest lap'] == 'Guest\\_B 1:23.500', 'the fastest lap')
check(e.footer and e.footer.text:find('^Every driver is home or out')
  or e.footer.text:find('^Ended by Guest_A'), 'why it ended, in the footer')
check(e.timestamp and e.timestamp:match('^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$'), 'a timestamp')

st = lastState(0).prmDiscord
check(st.sending == true, 'the panel says it is sending')

-- Discord accepts it.
answer(0, '204', '')
check(discord.job == nil and discord.last and discord.last.ok and discord.last.what == 'race results',
  'a 204 is a post that landed')
check(read(JOB .. '/post.cfg') == nil and read(JOB .. '/payload.json') == nil,
  'and every file it wrote is gone, the URL first')
RM_DiscordTick()
check(#commands == 1, 'nothing more to send')

-- ---------------------------------------------------------------------------
-- 6. A deleted webhook: told, kept for Retry
-- ---------------------------------------------------------------------------
chat = {}
runRace()
RM_DiscordTick()
answer(0, '404', '{"message": "Unknown Webhook", "code": 10015}')
check(discord.last and not discord.last.ok and discord.last.error:find('no such webhook', 1, true),
  'a 404 says the webhook is gone')
check(said('Discord: the race results were not posted', 0) and said('were not posted', 3)
  and not said('were not posted', 1), 'the admins are told in chat, the drivers are not')
st = lastState(0).prmDiscord
check(st.canRetry == true and st.last.ok == false, 'the panel offers Retry')
RM_onDiscordRetry(1)
check(#discord.queue == 0, 'a driver cannot retry')
RM_onDiscordRetry(3)
check(#discord.queue == 1 and discord.failed == nil, 'a moderator can')
RM_DiscordTick()
answer(0, '200', '{"id":"1"}')
check(discord.last.ok and lastNotice(3) == 'Posted the race results to Discord.',
  'and whoever pressed it hears it went')

-- ---------------------------------------------------------------------------
-- 7. Slow down, and no connection: tried again, then given up
-- ---------------------------------------------------------------------------
runRace()
RM_DiscordTick()
answer(0, '429', '{"message": "You are being rate limited.", "retry_after": 2.5}')
local job = discord.queue[1]
check(job and job.tries == 1 and job.notBefore - os.time() >= 3 and job.notBefore - os.time() <= 4,
  'a 429 waits as long as Discord asked')
job.notBefore = 0
RM_DiscordTick()
answer(7, '000', '')
job = discord.queue[1]
check(job and job.tries == 2, 'could not connect: tried again')
job.notBefore = 0
RM_DiscordTick()
answer(6, '000', '')
check(#discord.queue == 0 and discord.last.error:find('could not look up discord.com', 1, true),
  'the third failure gives up and says why')
discord.failed = nil

-- Not worth trying twice.
runRace()
RM_DiscordTick()
answer(0, '400', '{"message": "Invalid Form Body", "code": 50035}')
check(#discord.queue == 0 and discord.last.error:find('Invalid Form Body', 1, true),
  'a refused post is not sent again, and Discord\'s reason is shown')
check(discord.postError(127, '', '') == 'curl is not installed on this server'
  and discord.postError(9009, '', ''):find('curl.exe is missing', 1, true),
  'no curl says so')
discord.failed = nil

-- ---------------------------------------------------------------------------
-- 8. What is posted
-- ---------------------------------------------------------------------------
RM_onDiscordSet(0, '{"post":{"race":false},"attach":false}')
saved = host.jsonParse(read(CFG_FILE) or '{}')
check(saved.post.race == false and saved.attach == false and saved.webhook == HOOK,
  'a toggle keeps the webhook')
runRace()
check(#discord.queue == 0, 'races off: nothing queued')

RM_onDiscordSet(0, '{"post":{"race":true,"quali":true}}')
startQuali()
lap(0, 70); lap(1, 70); lap(2, 70)
lap(0, 85.5); lap(1, 84.25)
RM_onEndRace(0)
check(#discord.queue == 1, 'qualifying on: it posts when it closes')
RM_DiscordTick()
body = host.jsonParse(read(JOB .. '/payload.json') or '{}')
e = body.embeds and body.embeds[1] or {}
check(e.title == 'Qualifying results' and body.attachments == nil, 'qualifying, nothing attached')
desc = e.description or ''
local p1 = desc:find('P1   Guest_B', 1, true)
local p2 = desc:find('P2   Guest_A', 1, true)
check(p1 and p2 and p1 < p2, 'ordered by best lap, not by starting slot')
check((e.fields or {})[1] and e.fields[1].name == 'Pole' and e.fields[1].value == 'Guest\\_B 1:24.250',
  'the pole')
check(desc:find('Guest_B            1:24.250  1\n', 1, true) and not desc:find('cut', 1, true),
  'with nothing cut, Laps is the count alone')
answer(0, '204', '')

-- Laps that set no time for a cut are laps completed, and said to be.
RM_onSetTrackLimits(0, '{"enabled":true}')
local function cut(pid, t) RM_onLap(pid, '{"lapTime":' .. t .. ',"cut":true}') end
startQuali()
lap(0, 70); lap(1, 70); lap(2, 70)
lap(0, 85.5); cut(1, 60); cut(1, 61)
RM_onEndRace(0)
RM_DiscordTick()
body = host.jsonParse(read(JOB .. '/payload.json') or '{}')
desc = body.embeds and body.embeds[1].description or ''
check(desc:find('P2   Guest_B            -         2 (2 cut)', 1, true) ~= nil,
  'two laps cut: both counted, no time (' .. desc .. ')')
check(desc:find('Guest_A            1:25.500  1\n', 1, true) ~= nil, 'a clean driver has the count alone')
answer(0, '204', '')
startRace()
lap(0, 60); lap(1, 61); lap(2, 62); lap(3, 63)
cut(0, 84.25); lap(1, 85.5)
RM_onEndRace(0)
RM_DiscordTick()
body = host.jsonParse(read(JOB .. '/payload.json') or '{}')
desc = body.embeds and body.embeds[1].description or ''
check(desc:find('Best      Cut Time', 1, true) and desc:find('P1   Guest_A            -         1   ', 1, true)
  and desc:find('P2   Guest_B            1:25.500  -   ', 1, true), 'a race with a lap cut has the column (' .. desc .. ')')
check(desc:find('Cut: laps completed that set no time', 1, true) ~= nil, 'and says what it is')
answer(0, '204', '')
RM_onSetTrackLimits(0, '{"enabled":false}')

-- A race stopped to be run again is not a round, and posts nothing.
RM_onDiscordSet(0, '{"post":{"quali":false}}')
startRace()
lap(0, 60); lap(1, 61)
RM_onRestartFromGrid(0)
check(#discord.queue == 0, 'a race restarted from the grid posts nothing')
RM_onStartCountdown(0)
RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
RM_onEndRace(0)
check(#discord.queue == 1, 'its rerun does')
discord.queue = {}

-- ---------------------------------------------------------------------------
-- 9. Derby and drag, through their builders
-- ---------------------------------------------------------------------------
local players = host.players
local derby = discord.build.derby({
  list = {
    { name = 'Guest_C', status = 'winner' },
    { name = 'Guest_A', status = 'eliminated', reason = 'Out of bounds', elimTime = 95.2 },
  },
  duration = 130, winner = 'Guest_C', arena = 'Pit', reason = 'last man standing: Guest_C',
})
desc = derby.embed.description
check(derby.embed.title == 'Demo derby results' and desc:find('**Pit** on', 1, true)
  and desc:find('2:10', 1, true), 'a derby: the arena and how long it ran')
check(desc:find('P1   Guest_C            WINNER', 1, true)
  and desc:find('P2   Guest_A            Out of bounds    1:35', 1, true), 'who went out, and when')
check(derby.embed.fields[1].value == 'Guest\\_C', 'and the winner')

local drag = discord.build.drag({
  list = { { pos = 1, name = 'Guest_B', wins = 3, losses = 0, bestET = 9.8765, bestRT = 0.123 },
           { pos = 2, name = 'Guest_A', wins = 2, losses = 1, bestET = 10.1 } },
  champion = 'Guest_B', format = 'single', entrants = 2,
})
desc = drag.embed.description
check(drag.embed.title == 'Drag tournament results' and desc:find('Single elimination', 1, true)
  and desc:find('2 entrants', 1, true), 'a drag tournament: the format and the field')
check(desc:find('P1   Guest_B            3-0   9.877    0.123', 1, true)
  and desc:find('P2   Guest_A            2-1   10.100   -', 1, true), 'records and best times')

check(discord.build.derby({ list = {} }) == nil and discord.build.drag({}) == nil,
  'nothing to post when nobody took part')

-- Long fields stop at M.ROWS and say where the rest are.
local long = {}
for i = 1, 25 do long[i] = { pos = i, name = 'Driver' .. i, wins = 0, losses = 1 } end
desc = discord.build.drag({ list = long, format = 'points', attached = true }).embed.description
check(desc:find('Driver20', 1, true) and not desc:find('Driver21', 1, true)
  and desc:find('and 5 more in the results file attached', 1, true), 'twenty rows, then a note')
-- The note names only a file that is there: Save results decides the server's.
desc = discord.build.drag({ list = long, format = 'points', file = 'x.txt' }).embed.description
check(desc:find('and 5 more in the results file on the server', 1, true),
  'not attached, but saved on the server: the note says the server')
desc = discord.build.drag({ list = long, format = 'points' }).embed.description
check(desc:find('and 5 more', 1, true) and not desc:find('results file', 1, true),
  'kept nowhere: the note names no file')

-- A fault in a builder never reaches the session.
local realBuild = discord.build.race
discord.build.race = function () error('boom') end
local ok = pcall(host.race.discordPost, 'race', {})
discord.build.race = realBuild
check(ok and printed[#printed]:find('Discord post failed: ', 1, true), 'a builder fault is caught')

-- ---------------------------------------------------------------------------
-- 10. Results that change after the race: its message is edited
-- ---------------------------------------------------------------------------
discord.queue, discord.failed = {}, nil
RM_onDiscordSet(0, '{"post":{"race":true},"attach":true}')
RM_onSetReviewRule(0, '{"key":"reviewMinutes","value":10}')
local function steward(pid, action, extra)
  RM_onSteward(0, string.format('{"pid":%d,"action":"%s"%s}', pid, action, extra or ''))
end
-- What the script on its way would send: curl's config and the message.
local function going()
  RM_DiscordTick()
  body = host.jsonParse(read(JOB .. '/payload.json') or '{}')
  local by = {}
  for _, f in ipairs(body.embeds and body.embeds[1].fields or {}) do by[f.name] = f.value end
  return read(JOB .. '/post.cfg') or '', body.embeds and body.embeds[1].title, by
end
runRace()
local cfg, title, by = going()
check(cfg == 'url = "' .. HOOK .. '?wait=true"\n', 'Discord is asked for the message it makes')
check(title == 'Race results (provisional)' and by.Provisional:find('until <t:%d+:t>%.$'),
  'which says the results are provisional, and until when')
local ended = body.embeds[1].timestamp

-- Two rulings while it is on its way are one edit after it.
local realTime = os.time
os.time = function (t) return t and realTime(t) or realTime() + 300 end
steward(0, 'time', ',"seconds":30,"reason":"*Late* move"')
steward(3, 'dq')
os.time = realTime
check(#discord.queue == 1, 'two rulings wait as one post')
answer(0, '200', '{"type":0,"id":"998877665544332211","channel_id":"1"}')
cfg, title, by = going()
check(cfg == 'url = "' .. HOOK .. '/messages/998877665544332211"\nrequest = "PATCH"\n', 'the same message is edited')
check((by['After the race'] or ''):gsub('\\', '') == 'Guest_A +30.0s time penalty (Late move)\nGuest_D disqualified: Race Control',
  'with a line for each ruling (got ' .. tostring(by['After the race']) .. ')')
check(body.username == nil and body.avatar_url == nil, 'and no name or picture, which an edit cannot change')
check(#body.attachments == 1 and read(JOB .. '/' .. body.attachments[1].filename):find('After the race: Guest_A', 1, true),
  'the new file takes the old one\'s place')
check(body.allowed_mentions and #body.allowed_mentions.parse == 0, 'and still nobody is pinged')
check(body.embeds[1].timestamp == ended, 'the time is when the race ended')
answer(0, '200', '{"id":"998877665544332211"}')
check(discord.last.ok and printed[#printed] == '[PhoenixRM] Discord: updated the race results', 'which the console says')
check(#discord.queue == 0, 'and that is all of it')

RM_onReviewOp(0, '{"op":"final"}')
cfg, title, by = going()
check(cfg:find('/messages/998877665544332211', 1, true) and title == 'Race results (final)' and by.Provisional == nil,
  'final, it says so')

-- Deleted there: posted again, and that one is edited from then on.
answer(0, '404', '{"message": "Unknown Message", "code": 10008}')
cfg, title = going()
check(cfg == 'url = "' .. HOOK .. '?wait=true"\n' and body.username == 'Phoenix Race Manager',
  'a message deleted on Discord is posted again')
answer(0, '200', '{"id":"1234567890"}')
steward(0, 'time', ',"seconds":-30')
cfg, title = going()
check(cfg:find('/messages/1234567890"', 1, true) and title == 'Race results (corrected)', 'and edited in its new place')

-- One that fails is kept, unless a newer one has taken its place.
for _ = 1, 3 do
  answer(0, '500', '')
  if discord.queue[1] then discord.queue[1].notBefore = 0 end
  RM_DiscordTick()
end
check(discord.failed ~= nil and said('Discord: the race results were not updated', 0), 'an edit that fails is kept for Retry')
steward(1, 'time', ',"seconds":5')
check(discord.failed == nil and #discord.queue == 1, 'until there is a newer one')
going()
steward(1, 'time', ',"seconds":5')
answer(0, '429', '{"retry_after": 20}')
check(#discord.queue == 1 and discord.queue[1].notBefore - os.time() >= 20 and discord.queue[1].tries == 0,
  'told to slow down, the newer one goes instead, when Discord asked')
discord.queue[1].notBefore = 0

-- A webhook changed since cannot edit it, so it posts.
RM_onDiscordSet(0, '{"webhook":"' .. HOOK:gsub('1122', '1123') .. '?thread_id=42","attach":false}')
cfg = going()
check(cfg:find('/webhooks/112333445566778899/', 1, true) and cfg:find('?wait=true&thread_id=42"\n', 1, true)
  and not cfg:find('PATCH', 1, true), 'through another webhook it is a new message, in its thread')
answer(0, '200', '{"id":"777"}')
steward(1, 'dq')
cfg = going()
check(cfg:find('/messages/777?thread_id=42"\nrequest = "PATCH"', 1, true), 'edited in that thread')
check((read(JOB .. '/payload.json') or ''):find('"attachments": []', 1, true), 'and with no file attached, the old one goes')
answer(0, '200', '{"id":"777"}')

-- Only a race's post is one that changes.
RM_onDiscordSet(0, '{"webhook":"' .. HOOK .. '","post":{"quali":true},"attach":true}')
startQuali()
lap(0, 70); lap(0, 85)
RM_onEndRace(0)
cfg = going()
check(cfg == 'url = "' .. HOOK .. '"\n', 'qualifying\'s is posted as before')
answer(0, '204', '')
RM_onDiscordSet(0, '{"post":{"quali":false}}')
RM_onSetReviewRule(0, '{"key":"reviewMinutes","value":0}')
runRace()
cfg, title, by = going()
check(title == 'Race results' and by.Provisional == nil and by['After the race'] == nil,
  'and with no review time a race\'s is the one it always was')
answer(0, '200', '{"id":"1"}')

-- ---------------------------------------------------------------------------
-- 11. A test message, and removing the webhook
-- ---------------------------------------------------------------------------
RM_onDiscordTest(3)
check(#discord.queue == 0, 'a moderator cannot send a test')
RM_onDiscordTest(0)
RM_DiscordTick()
body = host.jsonParse(read(JOB .. '/payload.json') or '{}')
check(body.embeds and body.embeds[1].title == 'Phoenix Race Manager is connected'
  and body.embeds[1].description:find('races, derbies, drag tournaments', 1, true),
  'the test says what will be posted')
answer(0, '401', '{"message": "Invalid Webhook Token"}')
check(lastNotice(0) and lastNotice(0):find('webhook token', 1, true) and discord.failed == nil,
  'a failed test is told to whoever sent it, and is not kept for Retry')

-- useWebhookName, set by hand: Discord shows the webhook's own name and avatar.
saved = host.jsonParse(read(CFG_FILE) or '{}')
saved.useWebhookName = true
write(CFG_FILE, host.jsonStringify(saved))
RM_onDiscordTest(0)
RM_DiscordTick()
body = host.jsonParse(read(JOB .. '/payload.json') or '{}')
check(body.embeds and body.username == nil and body.avatar_url == nil,
  'useWebhookName sends no name or avatar')
answer(0, '204', '')
RM_onDiscordSet(0, '{"post":{"quali":true}}')
saved = host.jsonParse(read(CFG_FILE) or '{}')
check(saved.useWebhookName == true and saved.post.quali == true, 'a toggle from the panel keeps it')
RM_onDiscordSet(0, '{"post":{"quali":false}}')

runRace()
check(#discord.queue == 1, 'a post is waiting')
RM_onDiscordSet(0, '{"clear":true}')
saved = host.jsonParse(read(CFG_FILE) or '{}')
check(saved.webhook == '' and saved.post.race == true, 'removed, the toggles kept')
RM_DiscordTick()
check(#discord.queue == 0 and discord.job == nil, 'and the waiting post is dropped, not sent')
st = lastState(0).prmDiscord
check(st.configured == false, 'the panel says it is off')

-- ---------------------------------------------------------------------------
-- 12. A hand-edited file that does not parse
-- ---------------------------------------------------------------------------
write(CFG_FILE, '{"webhook": "' .. HOOK .. '", oops')
runRace()
check(#discord.queue == 0, 'nothing is posted')
RM_onDiscordSet(0, '{"webhook":"' .. HOOK .. '"}')
check(read(CFG_FILE) == '{"webhook": "' .. HOOK .. '", oops', 'and the file is not written over')
RM_onRequestState(0)
check(lastState(0).prmDiscord.error ~= nil, 'the panel says why')

-- Leftovers from a post cut off by a restart are cleared at boot.
write(JOB .. '/post.cfg', 'url = "' .. HOOK .. '"\n')
discord.warm()
check(read(JOB .. '/post.cfg') == nil, 'warm clears what a post left behind')

-- ---------------------------------------------------------------------------
-- 13. The token never left the server
-- ---------------------------------------------------------------------------
local leaks = 0
for _, s in ipairs(sent) do
  local text = type(s.payload) == 'table' and host.jsonStringify(s.payload) or tostring(s.payload)
  if text:find(TOKEN, 1, true) then leaks = leaks + 1 end
end
for _, c in ipairs(chat) do if c.msg:find(TOKEN, 1, true) then leaks = leaks + 1 end end
for _, l in ipairs(printed) do if l:find(TOKEN, 1, true) then leaks = leaks + 1 end end
check(leaks == 0, 'the webhook token is in no client event, chat line or log line (found ' .. leaks .. ')')

os.remove(CFG_FILE)
print = realPrint
if fails == 0 then
  print('discord_test: ' .. checks .. ' checks, 0 failures')
else
  print('discord_test: ' .. fails .. ' FAILURES of ' .. checks .. ' checks')
  os.exit(1)
end
