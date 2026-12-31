-- Headless test for POSTS THE SERVER SENDS ITSELF (websend.lua): Discord and the
-- League Manager on a server with MP.WebSend (PhoenixMP), which starts no programs.
-- Run from the repo root: lua5.3 tests/websend_test.lua

local connected = { [0] = 'Guest_A', [1] = 'Guest_B' }
local sent, printed, asked, registered = {}, {}, {}, {}
local allowed = { 'https://discord.com/api/webhooks/' }

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function () end,
  GetPlayers = function () return { [0] = 'Guest_A', [1] = 'Guest_B' } end,
  TriggerClientEvent = function (target, event, payload)
    sent[#sent + 1] = { target = target, event = event, payload = payload }
  end,
  RegisterEvent = function (event, f) registered[event] = f end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/gridmap_v2/info.json' end,
}
function MP.WebAllowed(url)
  for _, site in ipairs(allowed) do
    if url:sub(1, #site) == site then return true end
  end
  return nil, (url:match('^https://([^/]+)') or 'this site') .. ' is not in `web` in server.toml'
end
function MP.WebSend(event, url, request)
  local ok, why = MP.WebAllowed(url)
  if not ok then return nil, why end
  asked[#asked + 1] = { event = event, url = url, request = request }
  return true
end

Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}

local realPrint = print
print = function (...) printed[#printed + 1] = table.concat({ ... }, ' ') end

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end

-- As installed there: no file that starts a program, and any try is a failure.
package.preload.hosttools = function () error("module 'hosttools' not found", 0) end
local programs, execute, popen = 0, os.execute, io.popen
local WINDOWS = package.config:sub(1, 1) == '\\'
FS = { CreateDirectory = function (dir)
  execute(WINDOWS and 'mkdir "' .. dir:gsub('/', '\\') .. '" 2>nul' or 'mkdir -p "' .. dir .. '"')
end, ListFiles = function (dir)
  local names = {}
  local p = popen(WINDOWS and 'dir /b /a-d "' .. dir:gsub('/', '\\') .. '" 2>nul' or 'ls -1 "' .. dir .. '" 2>/dev/null')
  for name in p:lines() do names[#names + 1] = (name:gsub('%s+$', '')) end
  p:close()
  return names
end }
os.execute = function () programs = programs + 1 end
io.popen = function () programs = programs + 1 end

local DATA = 'Resources/Server/PhoenixRM Server/Data'
os.remove(DATA .. '/discord.json')
os.remove(DATA .. '/prlm.json')
for _, name in ipairs(FS.ListFiles(DATA .. '/prlm/outbox')) do os.remove(DATA .. '/prlm/outbox/' .. name) end
dofile('server/RaceManager/main.lua')
local discord, prlm = require('discord'), require('prlm')

-- The answer of the site that was asked last, as the server hands it over.
local function answer(status, body)
  local last = asked[#asked]
  _G[registered[last.event]](status, body)
end
local function lastNotice()
  for i = #sent, 1, -1 do
    if sent[i].event == 'RM_Notice' and sent[i].target == 0 then return sent[i].payload.sub end
  end
end
local function lastState()
  for i = #sent, 1, -1 do
    if sent[i].event == 'RM_Update' and sent[i].target == 0 then return sent[i].payload end
  end
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onSetReadyCheck(0, '{"on":false}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onSetTotalLaps(0, '{"laps":1}')
RM_onSaveLayout(0, '{"name":"Club","width":20,"checkpoints":['
  .. '{"x":0,"y":0,"z":0,"hx":0,"hy":1},{"x":100,"y":0,"z":0,"hx":1,"hy":0}]}')
RM_onLoadLayout(0, '{"name":"Club"}')
local function runRace()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  RM_CountdownTick(); RM_CountdownTick(); RM_CountdownTick()
  RM_onLap(0, '{"lapTime":60}'); RM_onLap(1, '{"lapTime":61}')
  RM_onEndRace(0)
end
local function lastPart(a, name)
  for _, p in ipairs(a.request.parts or {}) do if p.name == name then return p end end
end
local HOOK = 'https://discord.com/api/webhooks/112233445566778899/AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-tokenTOKENtoken'

-- Discord -------------------------------------------------------------------
check(lastState() and lastState().prmDiscord and lastState().prmDiscord.online == true,
  'the panel has the Discord section, and no switch to turn on first')
allowed = {}
RM_onDiscordSet(0, '{"webhook":"' .. HOOK .. '"}')
check(discord.config().webhook == nil and (lastNotice() or ''):find('server.toml', 1, true),
  'a webhook on a site the owner has not listed is refused, saying where: ' .. tostring(lastNotice()))
allowed = { 'https://discord.com/api/webhooks/' }
RM_onDiscordSet(0, '{"webhook":"' .. HOOK .. '"}')
check(discord.config().webhook == HOOK, 'and taken once it is')
RM_onDiscordTest(0)
RM_DiscordTick()
local a = asked[1] or { request = { parts = { {} } } }
check(#asked == 1 and a.url == HOOK and a.request.method == 'POST'
  and a.request.parts[1].name == 'payload_json' and #a.request.parts == 1, 'the test message goes out')
RM_DiscordTick()
check(discord.job ~= nil, 'and is waited for')
answer(204, '')
RM_DiscordTick()
check(discord.job == nil and discord.last.ok and (lastNotice() or ''):find('Posted', 1, true), 'posted')

RM_onDiscordTest(0)
RM_DiscordTick()
answer(0, 'could not connect to it')
RM_DiscordTick()
check(discord.job == nil and discord.queue[1] and discord.queue[1].notBefore > os.time(),
  'a site that is down is tried again later')
discord.queue = {}

runRace()
RM_DiscordTick()
a = asked[#asked]
local file = lastPart(a, 'files[0]')
check(a.url:find('wait=true', 1, true) and file and file.file:match('%.txt$') and file.data:find('Guest_A', 1, true),
  'a race brings its results file')
answer(200, '{"id":"987"}')
RM_DiscordTick()
check(discord.last.ok and discord.last.what:find('race results', 1, true), 'and lands')

-- The League Manager --------------------------------------------------------
local KEY = 'prm_' .. string.rep('a1B2c3D4', 5)
check(not prlm.online(), 'no link, nothing to send')
local f = assert(io.open(DATA .. '/prlm.json', 'w'))
f:write('{"schema":"prlm-link/1","site":"https://phoenixrlm.com","league":{"id":"league_42","name":"PRA"},"label":"T","key":"'
  .. KEY .. '"}')
f:close()
check(not prlm.online(), "a league's site the owner has not listed: an admin's PC sends, as before")
allowed[2] = 'https://phoenixrlm.com'
check(prlm.online(), 'listed, the server sends')
RM_onPrlmTest(0)
RM_PrlmTick()
a = asked[#asked]
check(a.url == 'https://phoenixrlm.com/api/v1/prm/ping' and a.request.method == 'GET' and a.request.key == KEY, 'Test asks the league')
answer(200, '{"league":{"name":"PRA"}}')
RM_PrlmTick()
check(prlm.checked and prlm.checked.ok and prlm.checked.league == 'PRA', 'and says which one answered')
runRace()
RM_PrlmTick()
a = asked[#asked]
check(a.url == 'https://phoenixrlm.com/api/v1/prm/submissions' and a.request.method == 'POST'
  and tostring(a.request.body):find('prm-results/1', 1, true), 'a race goes to the league')
answer(200, '{}')
RM_PrlmTick()
check(prlm.last and prlm.last.ok, 'and lands')
RM_PrlmTick()
check(prlm.job == nil, 'once')

for _, line in ipairs(printed) do
  check(not line:find('tokenTOKEN', 1, true) and not line:find(KEY, 1, true), 'no secret on the console: ' .. line)
end
check(programs == 0, 'no program was started')
os.remove(DATA .. '/discord.json')
os.remove(DATA .. '/prlm.json')
realPrint(string.format('websend_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
