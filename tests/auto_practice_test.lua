-- Headless test for AUTO PRACTICE on the server (server/RaceManager/practice.lua
-- and its hooks in main.lua).
--
--   * While the server is idle on a circuit, every client is told to time
--     itself on that track (RM_Practice, auto). Told on a CHANGE: a session
--     forming or ending, a track loading, the switch flipping. A sprint gets
--     nothing.
--   * A client that has just been sent the track is told on its own.
--   * The switch is an admin's, on by default, and kept in Data/practice.json.
--   * The loaded track comes back after a restart while the switch is on, and
--     not after it was cleared or deleted.
--
-- Run from the repo root: lua5.3 tests/auto_practice_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local DATA = 'Resources/Server/PhoenixRM Server/Data'
local FILE = DATA .. '/practice.json'
local MAP_FILE = DATA .. '/Race Layout/autoprac_test.json'
os.remove(FILE)
os.remove(MAP_FILE)

local connected = { [0] = 'Admin', [1] = 'Alice', [2] = 'Bob' }
local lastState, chatLog = nil, {}
local told = {}      -- every RM_Practice: { target, payload }
local applied = {}   -- every RM_ApplyLayout: { target, name }
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (_, msg) chatLog[#chatLog + 1] = msg end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' and target == -1 then lastState = payload end
    if event == 'RM_Practice' then told[#told + 1] = { target = target, payload = payload } end
    if event == 'RM_ApplyLayout' then applied[#applied + 1] = { target = target, name = payload.name } end
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  RemoveVehicle = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/autoprac_test/info.json' end,
}
Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}

local function read(path)
  local f = io.open(path, 'r')
  if not f then return nil end
  local t = f:read('*a')
  f:close()
  return t
end

-- A COLD start: the module is required afresh, as a restart does.
local function boot()
  package.loaded.practice = nil
  dofile('server/RaceManager/main.lua')
  onInit()
  RM_onLogin(0, '{"password":"phoenix"}')
  RM_onSetReadyCheck(0, '{"on":false}')
  for pid in pairs(connected) do RM_onPlayerJoin(pid) end
end

local function lastTo(target)
  for i = #told, 1, -1 do
    if told[i].target == target then return told[i].payload end
  end
end
local function lastApplied()
  return applied[#applied] and applied[#applied].name
end

local GATES = '[{"x":0,"y":100,"z":0,"hx":0,"hy":1},{"x":0,"y":200,"z":0,"hx":0,"hy":1}]'
local function save(name, extra)
  RM_onSaveLayout(0, '{"name":"' .. name .. '","width":20,"checkpoints":' .. GATES
    .. (extra or '') .. '}')
end
local function loadTrack(name) RM_onLoadLayout(0, '{"name":"' .. name .. '"}') end

-- ---------------------------------------------------------------------------
-- The module alone defines nothing global (it sorts after main.lua)
-- ---------------------------------------------------------------------------
do
  local before = {}
  for k in pairs(_G) do before[k] = true end
  dofile('server/RaceManager/practice.lua')
  local added = {}
  for k in pairs(_G) do if not before[k] then added[#added + 1] = k end end
  check(#added == 0, 'practice.lua alone defines no globals (got ' .. table.concat(added, ', ') .. ')')
end

boot()

-- ---------------------------------------------------------------------------
-- 1. On by default; nothing to time before a track is loaded
-- ---------------------------------------------------------------------------
check(lastState.autoPractice == true, 'auto practice is on as shipped')
check(#told == 0, 'with no track loaded, no client is told to time anything')

save('GP')
save('National')
save('Sprint', ',"pointToPoint":true')

-- ---------------------------------------------------------------------------
-- 2. A track loads: everyone is told, after the track itself
-- ---------------------------------------------------------------------------
told, applied = {}, {}
loadTrack('GP')
local t = lastTo(-1)
check(t and t.on == true and t.auto == true and t.layout == 'GP',
  'loading a circuit tells every client to time itself on it')
check(#applied > 0 and applied[#applied].target == -1 and lastApplied() == 'GP',
  'and the track went out to everybody first')

-- Nothing new on a push that changes nothing.
local n = #told
RM_onSetTotalLaps(0, '{"laps":7}')
check(#told == n, 'a state push that moves nothing tells nobody again')

-- ---------------------------------------------------------------------------
-- 3. A client that just got the track is told on its own
-- ---------------------------------------------------------------------------
told = {}
RM_onRequestState(2, '')
t = lastTo(2)
check(t and t.on == true and t.layout == 'GP', 'a client asking for state with no track is told, by itself')
check(lastTo(-1) == nil, 'and nobody else is')
told = {}
RM_onRequestState(2, '{"haveTrack":true}')
check(lastTo(2) == nil, 'a client that already holds a track (a UI reload) is not told again')

-- ---------------------------------------------------------------------------
-- 4. A session ends it; the end of the session starts it again
-- ---------------------------------------------------------------------------
told = {}
RM_onGenerateGrid(0)
check(lastState.phase == 'grid', 'a grid formed')
t = lastTo(-1)
check(t and t.on == false and t.auto == true, 'forming a grid tells every client to stop')
told = {}
RM_onEndRace(0)
check(lastState.phase == 'waiting', 'stood down before the lights')
t = lastTo(-1)
check(t and t.on == true and t.layout == 'GP', 'back to waiting, everyone is timed again')

-- ---------------------------------------------------------------------------
-- 5. Another track: told the new one. A sprint: told to stop
-- ---------------------------------------------------------------------------
told = {}
loadTrack('National')
t = lastTo(-1)
check(t and t.on == true and t.layout == 'National', 'loading another circuit moves everyone onto it')
told = {}
loadTrack('Sprint')
t = lastTo(-1)
check(t and t.on == false, 'a sprint stage has no line to lap: everyone stops')
loadTrack('GP')

-- ---------------------------------------------------------------------------
-- 6. The switch: admins only, kept in Data/practice.json
-- ---------------------------------------------------------------------------
told = {}
RM_onSetAutoPractice(1, '{"on":false}')
check(lastState.autoPractice == true and #told == 0, 'a driver cannot switch it off')
RM_onSetAutoPractice(0, '{"on":false}')
check(lastState.autoPractice == false, 'an admin can')
t = lastTo(-1)
check(t and t.on == false, 'and every client stops')
check((read(FILE) or ''):find('"auto": false', 1, true) ~= nil, 'the switch is written to Data/practice.json')
told = {}
RM_onRequestState(2, '')
check(lastTo(2) == nil, 'switched off, a joining client is not told to time anything')
RM_onSetAutoPractice(0, '{"on":true}')
t = lastTo(-1)
check(lastState.autoPractice == true and t and t.on == true and t.layout == 'GP',
  'switched back on, everyone is timed on the loaded track')

-- ---------------------------------------------------------------------------
-- 7. A restart brings the track back
-- ---------------------------------------------------------------------------
loadTrack('National')
told, applied = {}, {}
boot()
check(lastState.layoutName == 'National', 'after a restart the server is on the track it was on')
check(lastApplied() == 'National', 'and sent it to everybody')
check(lastTo(-1) and lastTo(-1).on == true and lastTo(-1).layout == 'National',
  'and auto practice is running on it')
check(lastState.autoPractice == true, 'the switch came back on')

-- Switched off, the restart is clean, as it always was.
RM_onSetAutoPractice(0, '{"on":false}')
boot()
check(lastState.autoPractice == false, 'switched off, it stays off over a restart')
check(lastState.layoutName == '', 'and the server boots with no track, as before')
RM_onSetAutoPractice(0, '{"on":true}')

-- Cleared on purpose: not brought back.
loadTrack('GP')
RM_onClearTrackState(0)
boot()
check(lastState.layoutName == '', 'a track cleared on purpose does not come back after a restart')

-- Deleted: not brought back, and nothing breaks.
loadTrack('GP')
RM_onDeleteLayout(0, '{"name":"GP"}')
boot()
check(lastState.layoutName == '', 'a deleted track does not come back after a restart')

-- ---------------------------------------------------------------------------
-- 8. A broken file: defaults, and left as it is
-- ---------------------------------------------------------------------------
do
  local f = io.open(FILE, 'w'); f:write('{"auto": oops'); f:close()
end
boot()
check(lastState.autoPractice == true, 'a broken Data/practice.json boots on the defaults')
RM_onSetAutoPractice(0, '{"on":false}')
check(read(FILE) == '{"auto": oops', 'and is never written over')

os.remove(FILE)
os.remove(MAP_FILE)
print(string.format('%d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
