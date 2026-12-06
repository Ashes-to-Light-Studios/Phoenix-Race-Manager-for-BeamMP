-- Headless test for AUTO PRACTICE on the server (server/RaceManager/practice.lua
-- and its hooks in main.lua).
--
--   * Every state push says whether auto practice may run (autoPracticeNow):
--     switch on and no session, with or without a track loaded. The client
--     times whatever circuit it holds and checks the type itself.
--   * The targeted RM_Practice auto messages are off (practice.lua M.targeted).
--   * A track picked in the practice list (forPractice + auto) is the track
--     only: no run, so auto practice times it.
--   * A driver on a track of their own keeps it when the server loads or
--     clears its track; a grid gives everyone the server's. The server's
--     track is in every driver's list and may be picked, approved or not.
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
local stateTo = {}   -- [target] = last RM_Update
local told = {}      -- every RM_Practice: { target, payload }
local applied = {}   -- every RM_ApplyLayout: { target, name }
local cleared = {}   -- every RM_ClearTrack target
local lists = {}     -- [target] = the last RM_Layouts names, as a set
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
    if event == 'RM_Update' then stateTo[target] = payload end
    if event == 'RM_Practice' then told[#told + 1] = { target = target, payload = payload } end
    if event == 'RM_ApplyLayout' then applied[#applied + 1] = { target = target, name = payload.name } end
    if event == 'RM_ClearTrack' then cleared[#cleared + 1] = target end
    if event == 'RM_Layouts' then
      local set = {}
      for _, l in ipairs(payload.layouts or {}) do set[l.name] = true end
      lists[target] = set
    end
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
-- 1. On by default; allowed with no track loaded (a driver may hold their own)
-- ---------------------------------------------------------------------------
check(lastState.autoPractice == true, 'auto practice is on as shipped')
check(lastState.autoPracticeNow == true, 'and may run with no track loaded on the server')
check(#told == 0, 'no targeted auto message: the state push carries it')

save('GP')
save('National')
save('Sprint', ',"pointToPoint":true')

-- ---------------------------------------------------------------------------
-- 2. A track loads: it goes out, and the push still allows timing
-- ---------------------------------------------------------------------------
told, applied = {}, {}
loadTrack('GP')
check(#applied > 0 and applied[#applied].target == -1 and lastApplied() == 'GP',
  'the track went out to everybody')
check(lastState.autoPracticeNow == true and #told == 0, 'and the state push allows timing on it')

-- ---------------------------------------------------------------------------
-- 3. A client asking for state hears it on its own push
-- ---------------------------------------------------------------------------
told, stateTo = {}, {}
RM_onRequestState(2, '')
check(stateTo[2] and stateTo[2].autoPracticeNow == true, 'a client asking for state is told it may time itself')
check(#told == 0, 'with no targeted auto message after the track')

-- ---------------------------------------------------------------------------
-- 4. A session ends it; the end of the session allows it again
-- ---------------------------------------------------------------------------
RM_onGenerateGrid(0)
check(lastState.phase == 'grid', 'a grid formed')
check(lastState.autoPracticeNow == false, 'forming a grid tells every client to stop')
RM_onEndRace(0)
check(lastState.phase == 'waiting', 'stood down before the lights')
check(lastState.autoPracticeNow == true, 'back to waiting, everyone is timed again')

-- ---------------------------------------------------------------------------
-- 5. A sprint: the client checks the type, which the push carries
-- ---------------------------------------------------------------------------
loadTrack('Sprint')
check(lastState.pointToPoint == true and lastState.autoPracticeNow == true,
  'a sprint is sent as one, and the client refuses to lap it')
loadTrack('GP')

-- ---------------------------------------------------------------------------
-- 6. The switch: admins only, kept in Data/practice.json
-- ---------------------------------------------------------------------------
RM_onSetAutoPractice(1, '{"on":false}')
check(lastState.autoPractice == true and lastState.autoPracticeNow == true, 'a driver cannot switch it off')
RM_onSetAutoPractice(0, '{"on":false}')
check(lastState.autoPractice == false, 'an admin can')
check(lastState.autoPracticeNow == false, 'and every client stops')
check((read(FILE) or ''):find('"auto": false', 1, true) ~= nil, 'the switch is written to Data/practice.json')
stateTo = {}
RM_onRequestState(2, '')
check(stateTo[2] and stateTo[2].autoPracticeNow == false, 'switched off, a joining client is not timed')
RM_onSetAutoPractice(0, '{"on":true}')
check(lastState.autoPractice == true and lastState.autoPracticeNow == true,
  'switched back on, everyone is timed again')
check(#told == 0, 'and no targeted auto message was ever sent')

-- ---------------------------------------------------------------------------
-- 6b. A track picked in the practice list: that driver's, the track only
-- ---------------------------------------------------------------------------
told, applied = {}, {}
RM_onLoadLayout(2, '{"name":"National","forPractice":true,"auto":true}')
check(#applied == 0, 'a track not open for practice is refused')
RM_onSetLayoutPractice(0, '{"name":"National","practice":true}')
told, applied = {}, {}
RM_onLoadLayout(2, '{"name":"National","forPractice":true,"auto":true}')
check(#applied == 1 and applied[1].target == 2 and applied[1].name == 'National',
  'an approved one goes to that driver alone')
check(#told == 0, 'with no practice run: auto practice times it')
check(lastState.layoutName == 'GP', 'and the server stays on its own track')
told = {}
RM_onLoadLayout(2, '{"name":"National","forPractice":true}')
check(#told == 1 and told[1].target == 2 and told[1].payload.on == true,
  'Start Practice still starts a run')
RM_onPracticeEnd(2)

-- ---------------------------------------------------------------------------
-- 6c. A server load keeps a driver's own track; the server's is in every list
-- ---------------------------------------------------------------------------
local function sentTo(list, target)
  for _, x in ipairs(list) do
    if (type(x) == 'table' and x.target or x) == target then return true end
  end
  return false
end
RM_onLoadLayout(2, '{"name":"National","forPractice":true,"auto":true}')
applied, cleared = {}, {}
loadTrack('Sprint')
check(not sentTo(applied, 2) and not sentTo(cleared, 2),
  'a driver on their own practice track keeps it when the server loads another')
check(sentTo(applied, 0) and sentTo(applied, 1) and sentTo(cleared, 1),
  'everyone else gets the server\'s, the admin who loaded it included')
check(lastState.layoutName == 'Sprint', 'and the driver is told the server\'s track to offer it')
check(lists[2] and lists[2]['Sprint'] and lists[2]['National'],
  'a driver\'s practice list has the server\'s track, open for practice or not')
applied = {}
RM_onLoadLayout(2, '{"name":"Sprint","forPractice":true,"auto":true}')
check(#applied == 1 and applied[1].target == 2 and applied[1].name == 'Sprint',
  'the driver can take the server\'s track although it is not open for practice')
applied = {}
loadTrack('GP')
check(sentTo(applied, -1), 'back on the server\'s track, the next load reaches them')

RM_onLoadLayout(2, '{"name":"National","forPractice":true,"auto":true}')
cleared = {}
RM_onClearTrackState(0)
check(not sentTo(cleared, 2) and sentTo(cleared, 1), 'clearing the server\'s track leaves a driver\'s own')
loadTrack('GP')
applied = {}
RM_onGenerateGrid(0)
check(sentTo(applied, -1), 'a grid gives everyone the server\'s track')
RM_onEndRace(0)
applied = {}
loadTrack('National')
check(sentTo(applied, -1), 'so the driver is on it, and the next load reaches them')
applied = {}
RM_onLoadLayout(2, '{"name":"GP","forPractice":true,"auto":true}')
check(#applied == 0, 'a track neither open for practice nor the server\'s is refused')
loadTrack('GP')

-- ---------------------------------------------------------------------------
-- 7. A restart brings the track back
-- ---------------------------------------------------------------------------
loadTrack('National')
told, applied = {}, {}
boot()
check(lastState.layoutName == 'National', 'after a restart the server is on the track it was on')
check(lastApplied() == 'National', 'and sent it to everybody')
check(lastState.autoPracticeNow == true, 'and auto practice may run on it')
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
