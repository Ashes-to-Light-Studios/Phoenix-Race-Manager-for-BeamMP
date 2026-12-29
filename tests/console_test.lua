-- Headless test for THE SERVER CONSOLE (server/RaceManager/console.lua), run
-- against the real server plugin in Lua 5.3, the same as BeamMP.
--
--   * Loading the file alone defines nothing; the handler comes from init().
--   * Only the console can use it: anything shaped like a player's event is
--     refused, and its admin rights last for one command.
--   * A line that is not ours is left to BeamMP. An answer is returned only on a
--     BeamMP that takes one safely (3.9.3), and nil below that.
--   * Every race rule can be set from it, so a rule added later is not missed.
--   * Values are checked, refused in words, and saved as the panel saves them.
--
-- Run from the repo root: lua5.3 tests/console_test.lua

local connected = { [0] = 'Admin', [1] = 'Bob' }
local version = { 3, 9, 3 }
local map = '/levels/gridmap_v2/info.json'
local sent, chat, out = {}, {}, {}

local function encode(v)
  if type(v) == 'string' then return string.format('%q', v):gsub('\\\n', '\\n') end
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
  SendChatMessage = function (pid, msg) chat[#chat + 1] = { pid = pid, msg = msg } end,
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
  DropPlayer = function () end,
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

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; io.write('FAIL: ' .. msg .. '\n') end
end

local function removeTree(path)
  if package.config:sub(1, 1) == '\\' then
    os.execute('rmdir /s /q "' .. path:gsub('/', '\\') .. '" 2>nul')
  else
    os.execute('rm -rf "' .. path .. '"')
  end
end
removeTree('Resources')

-- Everything the plugin prints, kept instead of shown.
local realPrint = print
print = function (...)
  local t = table.pack(...)
  for i = 1, t.n do t[i] = tostring(t[i]) end
  out[#out + 1] = table.concat(t, ' ')
end

do
  local before = {}
  for k in pairs(_G) do before[k] = true end
  local mod = dofile('server/RaceManager/console.lua')
  local added = {}
  for k in pairs(_G) do if not before[k] then added[#added + 1] = k end end
  check(#added == 0, 'console.lua alone defines no globals (got ' .. table.concat(added, ', ') .. ')')
  check(type(mod) == 'table' and type(mod.init) == 'function', 'it returns its module')
end

dofile('server/RaceManager/main.lua')
onInit()
check(type(RM_onConsoleInput) == 'function', 'RM_onConsoleInput is installed by init')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end

local console = require('console')
local rules = require('rules')

-- Types a line. What came back, and every line printed for it, as one string.
local function typed(line)
  out = {}
  local answer = RM_onConsoleInput(line)
  return table.concat(out, '\n'), answer
end
local function has(text, what) return text:find(what, 1, true) ~= nil end
local DATA = 'Resources/Server/PhoenixRM Server/Data'
local function read(p)
  local f = io.open(p, 'r')
  if not f then return '' end
  local s = f:read('a')
  f:close()
  return s
end
local function state(pid)
  sent = {}
  RM_onRequestState(pid, '')
  for i = #sent, 1, -1 do
    if sent[i].target == pid and sent[i].event == 'RM_Update' then return Util.JsonDecode(sent[i].payload) end
  end
  return {}
end

-- ---------------------------------------------------------------------------
-- Who, and which lines
-- ---------------------------------------------------------------------------
do
  local text, answer = typed('status')
  check(text == '' and answer == nil, 'a line that is not ours is left alone')
  text, answer = typed('prmx help')
  check(text == '' and answer == nil, 'a word that only starts with prm is not ours')
  text, answer = typed('prm help')
  check(answer == '', 'on BeamMP 3.9.3 the line is answered, so there is no "Unknown command"')
  check(has(text, 'prm, then') and has(text, 'set laps 25') and has(text, 'admin add NAME'), 'help lists the commands')
  for _, v in ipairs({ { 3, 9, 2 }, { 3, 9, 0 }, { 3, 4, 1 } }) do
    version = v
    text, answer = typed('prm help')
    check(answer == nil and has(text, 'set laps 25'),
      table.concat(v, '.') .. ': printed, and nothing returned (a returned value could crash it)')
  end
  version = { 4, 0, 0 }
  check(select(2, typed('prm help')) == '', 'a newer BeamMP is answered')
  version = { 3, 9, 3 }
  local realVersion = MP.GetServerVersion
  MP.GetServerVersion = nil
  check(select(2, typed('prm help')) == nil, 'no version to ask: nothing returned')
  MP.GetServerVersion = realVersion

  -- A player firing the event: (pid, text), and never anything else.
  out = {}
  check(RM_onConsoleInput(1, 'prm set laps 77') == nil and #out == 0, 'a player event is refused')
  check(RM_onConsoleInput('prm set laps 77', 'x') == nil and #out == 0, 'so is anything with a second value')
  check(state(1).totalLaps ~= 77, 'and it changed nothing')

  -- The rights end with the command, whoever claims the id.
  typed('prm set laps 8')
  RM_onSetTotalLaps(-2, '{"laps":66}')
  check(state(1).totalLaps == 8, 'the console id alone is worth nothing')
  check(typed('prm'):find('prm, then', 1, true) ~= nil, 'prm by itself is help')
  check(has(typed('prm nonsense'), 'There is no "prm nonsense"'), 'an unknown command says so')
end

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
do
  local seen, names = {}, {}
  for _, g in ipairs(console.GROUPS) do
    for _, e in ipairs(console.SETTINGS[g[1]]) do
      check(not names[e[1]], 'the name ' .. e[1] .. ' is used once')
      names[e[1]] = true
      if g[1] ~= 'server' then seen[e[2]] = true end
      check(#e[1] <= 20 and #e[3] <= 62, e[1] .. ' fits the console columns')
    end
  end
  for _, s in ipairs(rules.SPEC) do
    check(seen[s[1]], 'the rule ' .. s[1] .. ' is in console.lua: add it to SETTINGS')
    seen[s[1]] = nil
  end
  for key in pairs(seen) do check(false, key .. ' is in console.lua but is not a rule') end

  local text = typed('prm settings')
  for _, g in ipairs(console.GROUPS) do
    check(has(text, g[1]), 'prm settings names the group ' .. g[1])
    local group = typed('prm settings ' .. g[1])
    check(has(group, console.SETTINGS[g[1]][1][1]) and not has(group, 'failed'), 'prm settings ' .. g[1])
  end
  check(has(typed('prm settings laps'), 'laps in a race (1 to 500)'), 'one setting by name')
  check(has(typed('prm settings nope'), 'There is no group or setting'), 'an unknown one says so')

  check(has(typed('prm set laps 25'), 'laps is now 25') and state(0).totalLaps == 25, 'set laps')
  check(has(read(DATA .. '/rules.json'), '"totalLaps"') and has(read(DATA .. '/rules.json'), '25'),
    'kept over a restart, as the panel keeps it')
  check(has(typed('prm set laps 9999'), 'laps is still 25. It takes 1 to 500'), 'out of range is refused, not clamped')
  check(has(typed('prm set laps lots'), 'still 25'), 'so is a word')
  check(has(typed('prm set laps'), 'laps is 25'), 'no value: what it is now')
  check(has(typed('prm set LAPS = 12'), 'laps is now 12'), 'capitals and an equals sign are fine')
  check(has(typed('prm set'), 'prm set NAME VALUE'), 'nothing named: how to')
  check(has(typed('prm set nope 1'), 'There is no setting'), 'an unknown setting says so')
  check(has(typed('prm set resets unlimited'), 'resets is now -1') and state(0).maxResets == -1, 'resets unlimited')

  check(has(typed('prm set race-type timed'), 'Set the race time first'), 'a timed race needs a time')
  check(has(typed('prm set race-time 20m'), 'race-time is now 20m'), 'a time in minutes')
  check(state(0).raceMode == 'timed' and state(0).raceTimeLimit == 1200, 'makes it a timed race')
  typed('prm set race-type endurance')
  typed('prm set race-time 1h')
  check(state(0).raceMode == 'endurance' and state(0).raceTimeLimit == 3600, 'an endurance race stays one')
  typed('prm set race-time 0')
  check(state(0).raceMode == 'laps' and state(0).raceTimeLimit == 0, 'and 0 goes back to laps')
  check(has(typed('prm set race-time soon'), 'such as 90s, 20m or 1h'), 'a bad time says what one looks like')
  check(console.seconds('1:30') == 90 and console.seconds('1:00:00') == 3600 and console.seconds('90') == 90
    and console.seconds('2.5m') == 150 and console.seconds('-5') == nil, 'the ways to write a time')

  check(has(typed('prm set grid-order heats'), 'Draw up the heats first'), 'heat order needs heats')
  check(has(typed('prm set joker on'), 'no Joker Route') and not state(0).jokerEnabled,
    'the joker needs a track with one, and says so')
  check(has(typed('prm set reset-place checkpoint'), 'is now checkpoint'), 'a word setting')
  check(has(typed('prm set reset-place nowhere'), 'It takes checkpoint or inplace'), 'lists what it takes')
  check(has(typed('prm set tire-wear yes'), 'tire-wear is now on'), 'yes is on')
  check(has(typed('prm set pit-tire-time 2.5'), 'is now 2.5s'), 'half seconds')

  -- Custom grid order belongs to drivers connected now: another rule leaves it.
  RM_onLogin(0, '{"password":"phoenix"}')
  RM_onSetGridMode(0, '{"mode":"custom"}')
  if state(0).gridMode == 'custom' then
    typed('prm set laps 9')
    check(state(0).gridMode == 'custom', 'a custom grid order is left as it is')
  end

  -- The server's own.
  check(has(typed('prm set map-voting off'), 'map-voting is now off'), 'map voting')
  check(has(read(DATA .. '/config.json'), '"mapVoting": false'), 'saved to config.json')
  check(has(typed('prm set vote-percent 75'), 'is now 75'), 'the vote percent')
  check(has(typed('prm set vote-percent 0'), 'takes 1 to 100'), 'and its limits')
  check(has(typed('prm set save-results on'), 'is now on') and has(read(DATA .. '/config.json'), '"saveResultsOnServer": true'),
    'save results')
  check(has(typed('prm set auto-practice off'), 'is now off'), 'auto practice')
  check(has(typed('prm set display-names on'), 'is now on'), 'display names')
  check(has(typed('prm set approved-cars on'), 'is now on'), 'the garage list')
  typed('prm set approved-cars off')
  check(has(typed('prm set online-features on'), 'is now on'), 'online features')
  typed('prm set online-features off')
end

-- ---------------------------------------------------------------------------
-- Accounts
-- ---------------------------------------------------------------------------
do
  check(has(typed('prm admin add Phoenix Racer'), 'Phoenix Racer added to admins'), 'an admin by account name')
  check(has(read(DATA .. '/config.json'), 'Phoenix Racer'), 'on the list in config.json')
  check(has(typed('prm admins'), 'Phoenix Racer'), 'and in prm admins')
  check(has(typed('prm moderator add Phoenix Racer'), 'added to moderators'), 'moved to moderators')
  check(has(typed('prm moderator remove phoenix racer'), 'removed from moderators'), 'and taken off again')
  check(has(typed('prm admin add bad;name'), 'letters, digits'), 'a name is checked')
  check(has(typed('prm admin'), 'prm admin add NAME'), 'how to, with no name')

  local text = typed('prm password two words')
  check(has(text, 'password is changed') and not has(text, 'two words'), 'the password is never printed back')
  RM_onLogin(1, '{"password":"two words"}')
  check(state(1).youRole == 'admin', 'and it works in game')
end

-- ---------------------------------------------------------------------------
-- Tracks, maps and sessions
-- ---------------------------------------------------------------------------
do
  check(has(typed('prm tracks'), 'No tracks are saved'), 'no tracks yet')
  local gates = '[{"x":0,"y":0,"z":0,"width":10},{"x":50,"y":0,"z":0,"width":10},{"x":50,"y":50,"z":0,"width":10}]'
  local slots = '[{"x":0,"y":-5,"z":0,"rot":{"x":0,"y":0,"z":0,"w":1}},{"x":0,"y":-12,"z":0,"rot":{"x":0,"y":0,"z":0,"w":1}}]'
  for _, name in ipairs({ 'Grand Oval', 'Grand Road Course', 'Infield' }) do
    RM_onSaveLayout(0, string.format('{"name":"%s","width":10,"checkpoints":%s,"startPositions":%s}', name, gates, slots))
  end
  local text = typed('prm tracks')
  check(has(text, 'Grand Oval') and has(text, 'Infield'), 'prm tracks lists them')
  check(has(typed('prm track grand'), 'More than one track'), 'half a name that fits two is not guessed')
  check(has(typed('prm track infield'), '"Infield" is loaded for everyone'), 'a track by name')
  check(has(typed('prm status'), 'Infield'), 'and in prm status')
  check(has(typed('prm track nowhere'), 'No track called'), 'an unknown track')

  text = typed('prm maps')
  check(has(text, 'Italy') and has(text, 'the map now'), 'prm maps lists them')
  check(has(typed('prm map nowhere'), 'No map called'), 'an unknown map')
  check(has(typed('prm map coast'), 'More than one map'), 'and one that fits two')
  text = typed('prm map italy')
  check(has(text, 'Switching to Italy in 10 seconds'), 'a switch starts its countdown: ' .. text)
  check(has(typed('prm map stop'), 'called off'), 'and can be called off')
  check(has(typed('prm map stop'), 'No map switch'), 'once')

  check(has(typed('prm start'), 'Form a grid first'), 'start needs a grid')
  check(has(typed('prm end'), 'No session is running'), 'end needs a session')
  typed('prm set ready-check off')
  text = typed('prm grid')
  check(has(text, 'race grid is formed') and state(0).phase == 'grid', 'prm grid: ' .. text)
  check(has(typed('prm start'), 'countdown is running'), 'prm start')
  check(has(typed('prm set laps 3'), 'Not while a session is running'), 'a race length is locked in a session')
  check(has(typed('prm set caution-speed 60'), 'is now 60'), 'a caution speed is not, as on the panel')
  check(has(typed('prm track Grand Oval'), 'Not while a session'), 'nor can the track change')
  check(has(typed('prm end'), 'session is ended'), 'prm end')
  check(has(typed('prm update'), 'Extract the zip'), 'prm update says how')
end

-- ---------------------------------------------------------------------------
-- Event loops
-- ---------------------------------------------------------------------------
do
  check(has(typed('prm loops'), 'No event loops are saved'), 'prm loops with none')
  check(has(typed('prm loop stop'), 'No event loop is running'), 'prm loop stop with none running')
  console.run('RM_onSaveLayout', { name = 'Loop Track', width = 20, checkpoints = {
    { x = 0, y = 100, z = 0, hx = 0, hy = 1 }, { x = 0, y = 200, z = 0, hx = 0, hy = 1 } } })
  console.run('RM_onLoop', { op = 'save', loop = { name = 'Friday Night',
    events = { { kind = 'race', track = 'Loop Track', quali = 0 }, { kind = 'race', track = 'Loop Track' } } } })
  check(has(typed('prm loops'), 'Friday Night') and has(typed('prm loops'), '2 events'), 'prm loops lists them')
  check(has(typed('prm loop saturday'), 'No event loop called'), 'an unknown one says so')
  check(has(typed('prm loop friday'), 'is running'), 'prm loop NAME starts it, by part of its name')
  check(has(typed('prm status'), 'Friday Night, event 1 of 2: Loop Track'), 'and prm status says where it is')
  check(has(typed('prm loop skip'), 'Skipped ahead'), 'prm loop skip')
  check(has(typed('prm loop stop'), 'is stopped') and state(0).loop == nil, 'prm loop stop')
  check(has(typed('prm loop resume'), 'goes on') and state(0).loop ~= nil, 'prm loop resume')
  check(has(typed('prm loop resume'), 'running already'), 'not twice')
  typed('prm loop stop')
end

-- ---------------------------------------------------------------------------
-- A handler that breaks
-- ---------------------------------------------------------------------------
do
  local event, name, talk = MP.TriggerClientEvent, MP.GetPlayerName, MP.SendChatMessage
  local real = RM_onSetNametags
  RM_onSetNametags = function () error('boom') end
  check(has(typed('prm set display-names off'), 'boom'), 'an error is shown on the console')
  RM_onSetNametags = real
  check(MP.TriggerClientEvent == event and MP.GetPlayerName == name and MP.SendChatMessage == talk,
    'and the MP functions are put back')
  RM_onSetTotalLaps(-2, '{"laps":66}')
  check(state(0).totalLaps ~= 66, 'and the rights end with it')
end

removeTree('Resources')
print = realPrint
print(string.format('console_test: %d checks, %d failed', checks, fails))
if fails > 0 then os.exit(1) end
