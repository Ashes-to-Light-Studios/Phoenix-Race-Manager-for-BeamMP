-- Headless test for THE HOSTED VERSION: the release without the server files
-- that start other programs (FULL_ONLY in tools/deploy.py), for game hosts that
-- refuse them.
--
--   * No other server file starts a program, or mentions one that would.
--   * A server on the rest of them starts, races and answers its console with
--     every process call rigged to fail.
--   * The admin is told what is off and how to update.
--   * Maps: a loaded one switches at once; any other is refused with how to load
--     it; one added with BeamMP's `reloadmods` counts as loaded.
--   * Files left from a full install are not used.
--
-- Run from the repo root: lua5.3 tests/hosted_test.lua

local IS_WINDOWS = package.config:sub(1, 1) == '\\'
local realExecute, realPopen, realPrint = os.execute, io.popen, print

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; io.write('FAIL: ' .. msg .. '\n') end
end
local function has(text, what) return tostring(text):find(what, 1, true) ~= nil end

local function read(p)
  local f = io.open(p, 'rb')
  if not f then return nil end
  local s = f:read('a')
  f:close()
  return s
end
local function write(p, s)
  local f = assert(io.open(p, 'wb'), 'cannot write ' .. p)
  f:write(s)
  f:close()
end
local function mkdir(p)
  if IS_WINDOWS then realExecute('mkdir "' .. p:gsub('/', '\\') .. '" 2>nul')
  else realExecute('mkdir -p "' .. p .. '"') end
end
local function rmdir(p)
  if IS_WINDOWS then realExecute('rmdir /s /q "' .. p:gsub('/', '\\') .. '" 2>nul')
  else realExecute('rm -rf "' .. p .. '"') end
end
local function list(dir)
  local out = {}
  local p = realPopen(IS_WINDOWS and ('dir /b /a-d "' .. dir:gsub('/', '\\') .. '" 2>nul')
    or ('ls -1p "' .. dir .. '" 2>/dev/null | grep -v /'))
  for name in p:lines() do
    name = name:gsub('%s+$', '')
    if name ~= '' then out[#out + 1] = name end
  end
  p:close()
  return out
end

-- ---------------------------------------------------------------------------
-- Which files, and what is in them
-- ---------------------------------------------------------------------------
local fullOnly = {}
do
  local line = read('tools/deploy.py'):match('\nFULL_ONLY = %[([^%]]*)%]')
  check(line ~= nil, 'tools/deploy.py names what the hosted zip leaves out')
  for name in (line or ''):gmatch("'([^']+)'") do fullOnly[name] = true end
  check(fullOnly['hosttools.lua'] and fullOnly['update.lua'] and fullOnly['discord.lua'],
    'hosttools.lua, update.lua and discord.lua')
end

local SRC = 'server/RaceManager'
local PLUGIN = 'Resources/Server/PhoenixRM Server'
rmdir('Resources')
rmdir('custom_maps')
mkdir(PLUGIN)
mkdir('Resources/Client')

-- Comments too: a host's check reads words, not Lua.
local BANNED = { 'popen', 'os%.execute', 'powershell', 'curl', '%f[%w]wget', 'nohup', 'taskkill', 'cmd%.exe',
  'os%.exit', 'loadstring', 'Http%.', 'Start%-Process' }
for _, name in ipairs(list(SRC)) do
  if name:match('%.lua$') and not fullOnly[name] then
    local text = read(SRC .. '/' .. name)
    for _, word in ipairs(BANNED) do
      local n, where = 0, nil
      for line in (text .. '\n'):gmatch('([^\n]*)\n') do
        n = n + 1
        if line:find(word) then where = n; break end
      end
      check(not where, string.format('%s:%s has "%s", and the hosted version ships this file. '
        .. 'Put it in hosttools.lua', name, tostring(where), word))
    end
    write(PLUGIN .. '/' .. name, text)
  end
end
check(has(read('installer/hosted/README.txt'), 'hosttools.lua, update.lua and discord.lua'),
  'the hosted README names the same files')
-- It ships too, so it cannot name them even to say they are not used.
for _, word in ipairs(BANNED) do
  check(not read('installer/hosted/README.txt'):find(word), 'the hosted README does not say "' .. word .. '"')
end

-- The link game hosts use has no version in it: the file must be in every
-- release, under the one name.
do
  local LINK = '/releases/latest/download/PhoenixRM-hosted.zip'
  for _, p in ipairs({ 'README.md', 'docs/GAME-HOSTS.md', 'installer/hosted/README.txt',
      'docs/forum/rented-servers.md' }) do
    check(has(read(p), LINK), p .. ' links the newest hosted zip')
  end
  check(has(read('.github/workflows/package.yml'), 'dist/PhoenixRM-hosted.zip'),
    'and the release workflow publishes it')
  check(has(read('installer/hosted/README.txt'), '@VERSION@'), 'the hosted README says which version it is')
end

-- ---------------------------------------------------------------------------
-- A server on those files, with every process call rigged
-- ---------------------------------------------------------------------------
local started = {}
os.execute = function (cmd) started[#started + 1] = tostring(cmd); error('a process was started: ' .. tostring(cmd)) end
io.popen = os.execute
os.exit = function () started[#started + 1] = 'os.exit'; error('os.exit was called') end
function exit() started[#started + 1] = 'exit'; error('the server was stopped') end

FS = {
  CreateDirectory = function (p) mkdir(p); return true end,
  ListFiles = list,
  Remove = function (p) return os.remove(p) ~= nil end,
  Rename = function (a, b) return os.rename(a, b) end,
}

local connected = { [0] = 'Admin', [1] = 'Bob' }
local map = '/levels/gridmap_v2/info.json'
local sent, out, dropped = {}, {}, 0
local version = { 3, 9, 3 }

local function encode(v)
  if type(v) == 'string' then return string.format('%q', v) end
  if type(v) ~= 'table' then return tostring(v) end
  local t = {}
  if #v > 0 then
    for _, e in ipairs(v) do t[#t + 1] = encode(e) end
    return '[' .. table.concat(t, ',') .. ']'
  end
  for k, e in pairs(v) do t[#t + 1] = string.format('"%s":%s', tostring(k), encode(e)) end
  return '{' .. table.concat(t, ',') .. '}'
end

MP = {
  GetPlayerName = function (pid) return connected[pid] or '' end,
  SendChatMessage = function () end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  GetServerVersion = function () return table.unpack(version) end,
  TriggerClientEvent = function (target, event, payload)
    sent[#sent + 1] = { target = target, event = event, payload = payload }
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  RemoveVehicle = function () end,
  DropPlayer = function () dropped = dropped + 1 end,
  Settings = { Map = 0 },
  Get = function () return map end,
  Set = function (_, v) map = v end,
}
Util = {
  JsonEncode = encode,
  JsonDecode = function (s)
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}
print = function (...)
  local t = table.pack(...)
  for i = 1, t.n do t[i] = tostring(t[i]) end
  out[#out + 1] = table.concat(t, ' ')
end

-- A map zip with one level in it: an empty info.json, stored.
local function mapZip(level)
  local name = 'levels/' .. level .. '/info.json'
  local localHeader = 'PK\3\4' .. string.pack('<I2I2I2I2I2I4I4I4I2I2', 20, 0, 0, 0, 0, 0, 0, 0, #name, 0) .. name
  local central = 'PK\1\2' .. string.pack('<I2I2I2I2I2I2I4I4I4I2I2I2I2I2I4I4', 20, 20, 0, 0, 0, 0, 0, 0, 0,
    #name, 0, 0, 0, 0, 0, 0) .. name
  return localHeader .. central
    .. 'PK\5\6' .. string.pack('<I2I2I2I2I4I4I2', 0, 0, 1, 1, #central, #localHeader, 0)
end
mkdir('custom_maps')
write('custom_maps/store_track.zip', mapZip('store_track'))
write('Resources/Client/ready_track.zip', mapZip('ready_track'))
local function modsJson(names)
  local t = {}
  for _, n in ipairs(names) do
    t[#t + 1] = string.format('"%s": {"filesize": %d, "hash": "00", "protected": false}', n,
      #read('Resources/Client/' .. n))
  end
  write('Resources/Client/mods.json', '{' .. table.concat(t, ',') .. '}')
end
modsJson({ 'ready_track.zip' })

-- Left behind by a full install: never loaded.
write(PLUGIN .. '/update.lua', 'RM_strayUpdate = true return {}')

dofile(PLUGIN .. '/main.lua')
onInit()
local boot = table.concat(out, '\n')
check(RM_strayUpdate == nil, 'an update.lua left from a full install is not loaded')
check(has(boot, 'update.lua is left from a full install'), 'and the console says to delete it')
check(has(boot, 'Hosted version'), 'the console says which version this is')
check(has(boot, 'prm help'), 'and how to see its commands')
check(not has(boot, 'did not load') and not has(boot, "no file '"), 'with nothing that reads as an error: ' .. boot)
os.remove(PLUGIN .. '/update.lua')

for pid in pairs(connected) do RM_onPlayerJoin(pid) end
RM_onLogin(0, '{"password":"phoenix"}')
local function state(pid)
  sent = {}
  RM_onRequestState(pid, '')
  for i = #sent, 1, -1 do
    if sent[i].target == pid and sent[i].event == 'RM_Update' then return Util.JsonDecode(sent[i].payload) end
  end
  return {}
end
local function maps(pid)
  for i = #sent, 1, -1 do
    if sent[i].event == 'RM_Maps' and (pid == nil or sent[i].target == pid) then
      return Util.JsonDecode(sent[i].payload)
    end
  end
  return {}
end

-- ---------------------------------------------------------------------------
-- What the admin is told
-- ---------------------------------------------------------------------------
do
  local s = state(0)
  local u = s.prmUpdate
  check(type(u) == 'table' and u.hosted == true and u.online == false and has(u.releases, '/releases/latest'),
    'the Updates row gets the version and where the next one is')
  check(u and not u.canUpdate and u.phase == 'idle', 'and no button that could not work')
  check(s.onlineFeatures == nil, 'no Online features switch')
  check(s.prmDiscord == nil, 'and no Discord row')
  check(state(1).prmUpdate == nil, 'a driver is told nothing of it')
end

-- ---------------------------------------------------------------------------
-- Races run
-- ---------------------------------------------------------------------------
do
  RM_onSetReadyCheck(0, '{"on":false}')
  RM_onSetTotalLaps(0, '{"laps":2}')
  local gates = '[{"x":0,"y":0,"z":0,"width":10},{"x":50,"y":0,"z":0,"width":10},{"x":50,"y":50,"z":0,"width":10}]'
  local slots = '[{"x":0,"y":-5,"z":0,"rot":{"x":0,"y":0,"z":0,"w":1}},{"x":0,"y":-12,"z":0,"rot":{"x":0,"y":0,"z":0,"w":1}}]'
  RM_onSaveLayout(0, string.format('{"name":"Oval","width":10,"checkpoints":%s,"startPositions":%s}', gates, slots))
  RM_onLoadLayout(0, '{"name":"Oval"}')
  RM_onSetResultsSave(0, '{"server":true}')
  RM_onGenerateGrid(0)
  check(state(0).phase == 'grid', 'a grid forms')
  RM_onStartCountdown(0)
  for _ = 1, 5 do RM_CountdownTick() end
  check(state(0).phase == 'racing', 'and the race starts')
  RM_onEndRace(0)
  check(#list(PLUGIN .. '/Data/results') == 1, 'its results are saved on the server')
  for _ = 1, 100 do RM_Tick() end
end

-- ---------------------------------------------------------------------------
-- Maps
-- ---------------------------------------------------------------------------
do
  local mod = require('maps')
  sent = {}
  RM_onMapRequest(0, '{}')
  local m = maps(0)
  check(m.noRestart == true, 'the panel knows maps cannot restart the server')
  local by = {}
  for _, e in ipairs(m.list or {}) do by[e.name] = e end
  check(by.ready_track and by.ready_track.instant, 'a map BeamMP has listed switches at once')
  check(by.store_track and not by.store_track.instant, 'one in custom_maps does not')
  check(by.italy and by.italy.instant, 'a stock one does')

  sent = {}
  RM_onMapSwitch(0, '{"map":"store_track"}')
  check(mod.state.phase == 'idle' and has(maps(0).error, 'Resources/Client') and has(maps(0).error, 'reloadmods'),
    'a map in custom_maps is refused, with how to load it: ' .. tostring(maps(0).error))
  sent = {}
  RM_onMapVoteStart(1, '{"map":"store_track"}')
  check(mod.vote == nil and has(maps(1).error, 'Resources/Client'), 'and cannot be voted for')
  check(read('custom_maps/store_track.zip') ~= nil, 'its zip is not moved')

  -- Uploaded while the server runs, then `reloadmods`.
  write('Resources/Client/late_track.zip', mapZip('late_track'))
  sent = {}
  RM_onMapSwitch(0, '{"map":"late_track"}')
  check(mod.state.phase == 'idle' and has(maps(0).error, 'reloadmods'), 'a zip added since the start waits for reloadmods')
  modsJson({ 'ready_track.zip', 'late_track.zip' })
  RM_onMapSwitch(0, '{"map":"late_track"}')
  check(mod.state.phase == 'countdown' and mod.state.method == 'instant', 'and then switches with no restart')
  for _ = 1, mod.COUNTDOWN do RM_MapTick() end
  check(map == '/levels/late_track/info.json' and dropped == 2, 'the map is set and everyone is asked to rejoin')
  check(has(read(PLUGIN .. '/Data/mapPin.json') or '', 'late_track'), 'and kept for the next start')

  -- Replaced on disk since it was listed: its download would fail the hash.
  write('Resources/Client/ready_track.zip', mapZip('ready_track') .. 'changed')
  check(not mod.isInstant({ where = 'client', name = 'ready_track', zip = 'ready_track.zip' }),
    'a zip replaced since it was listed is not loaded')
  -- Before 3.9 there is no reloadmods, and a mods.json is from another server.
  version = { 3, 8, 2 }
  mod.boot = { at = os.time(), map = 'gridmap_v2', zips = { ['ready_track.zip'] = true } }
  check(mod.isInstant({ where = 'client', name = 'ready_track', zip = 'ready_track.zip' })
    and not mod.isInstant({ where = 'client', name = 'late_track', zip = 'late_track.zip' }),
    'an older BeamMP is judged on what it started with')
  version = { 3, 9, 3 }

  local set = MP.Set
  MP.Set = nil
  sent = {}
  RM_onMapSwitch(0, '{"map":"utah"}')
  check(has(maps(0).error, '3.6 or newer'), 'a BeamMP too old to set the map says so')
  MP.Set = set
end

-- ---------------------------------------------------------------------------
-- The console
-- ---------------------------------------------------------------------------
do
  local function typed(line)
    out = {}
    RM_onConsoleInput(line)
    return table.concat(out, '\n')
  end
  check(has(typed('prm status'), 'hosted version'), 'prm status says which version it is')
  check(has(typed('prm update'), '-hosted.zip'), 'prm update names the right zip')
  check(has(typed('prm update install'), '-hosted.zip'), 'and installs nothing')
  check(has(typed('prm set online-features on'), 'not part of this install'), 'there is no online switch')
  check(not has(typed('prm settings server'), 'online-features'), 'nor is one listed')
  check(has(typed('prm map store_track'), 'Resources/Client'), 'prm map says how to load one')
  check(has(typed('prm maps'), 'not loaded yet'), 'and prm maps marks it')
end

-- The League Manager: an admin's PC sends, the server never does.
do
  local prlm = require('prlm')
  check(prlm.canSend == false and not prlm.online(), 'prlm.lua does not send')
end

check(#started == 0, 'nothing tried to start or stop a program: ' .. table.concat(started, ' | '))

os.execute, io.popen = realExecute, realPopen
rmdir('Resources')
rmdir('custom_maps')
print = realPrint
print(string.format('hosted_test: %d checks, %d failed', checks, fails))
if fails > 0 then error('failed', 0) end
