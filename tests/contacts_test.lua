-- Headless test for the CONTACTS LOG test build (server/RaceManager/contacts.lua),
-- run against the real server plugin. Run from the repo root:
-- lua5.3 tests/contacts_test.lua

local connected = { [0] = 'Guest_A', [1] = 'Guest_B', [2] = 'Guest_C', [3] = 'Guest_D' }
local sent = {}

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function () end,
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
local printed = {}
print = function (...)
  local parts = {}
  for i = 1, select('#', ...) do parts[#parts + 1] = tostring(select(i, ...)) end
  printed[#printed + 1] = table.concat(parts, ' ')
end

dofile('server/RaceManager/main.lua')
local contacts = require('contacts')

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
local function lastState(target)
  for i = #sent, 1, -1 do
    local s = sent[i]
    if s.event == 'RM_Update' and s.target == target then return s.payload end
  end
end
local function lastTo(target, event)
  for i = #sent, 1, -1 do
    local s = sent[i]
    if s.event == event and s.target == target then return s.payload end
  end
end

onInit()
RM_onLogin(0, '{"password":"phoenix"}')
RM_onChangePassword(0, '{"password":"tuesday","role":"moderator"}')
RM_onLogin(3, '{"password":"tuesday"}')
for pid in pairs(connected) do RM_onPlayerJoin(pid) end

-- Off until a full admin starts it, and nobody else sees the row.
RM_onRequestState(0)
check(lastState(0).prmContacts and lastState(0).prmContacts.on == false, 'a full admin has the row, off')
RM_onRequestState(3)
check(lastState(3).prmContacts == nil, 'a moderator has no row')
RM_onRequestState(1)
check(lastState(1).prmContacts == nil, 'a driver has no row')
RM_onContact(1, '{"other":"2-0","dmg":10}')
check(contacts.stats == nil, 'reports are ignored while it is off')

RM_onContactLog(3, 'on')
check(contacts.on == false, 'a moderator cannot start it')
RM_onContactLog(0, 'on')
check(contacts.on == true and contacts.file ~= nil, 'a full admin starts a run')
check(lastTo(-1, 'RM_ContactLog') == 'on', 'every game is told to log')
RM_onRequestState(2)
check(lastTo(2, 'RM_ContactLog') == 'on', 'a game that joins later is told too')

-- Both sides report: one contact both games saw.
RM_onContact(1, '{"other":"2-0","dmg":120}')
check(#contacts.pending == 1, 'one side waits for the other')
RM_onContact(2, '{"other":"1-0","dmg":80}')
check(contacts.stats.both == 1 and #contacts.pending == 0, 'the other side confirms it')

-- One side only: one-sided once its window is over.
RM_onContact(1, '{"other":"3-0","dmg":5}')
check(#contacts.pending == 1, 'a report waits')
contacts.pending[1].at = os.time() - contacts.WINDOW - 1
contacts.sweep()
check(contacts.stats.oneSided == 1 and #contacts.pending == 0, 'unmatched, it is one-sided')

-- Nonsense is dropped.
RM_onContact(1, '{"other":"1-0"}')
RM_onContact(1, '{"other":"9-0"}')
RM_onContact(1, '{"other":"../x"}')
check(contacts.stats.reports == 3, 'its own car, a player who is not here and junk are not reports')

-- A flood is capped.
for _ = 1, contacts.PER_SECOND + 5 do RM_onContact(0, '{"other":"2-1","dmg":0}') end
check(contacts.stats.dropped >= 5, 'more than PER_SECOND reports a second are dropped')

-- A game that cannot tell says so.
RM_onContact(3, '{"unsupported":"this game build lists no collisions on its map data"}')
RM_onRequestState(0)
local row = lastState(0).prmContacts
check(row.on and row.both == 1 and row.oneSided == 1, 'the row counts both and one-sided')
check(row.unsupported and row.unsupported:find('Guest_D', 1, true), 'and names a game that cannot tell')

-- Stop: the rest are one-sided, the CSV holds every line, nothing else changed.
RM_onContactLog(0, 'off')
check(contacts.on == false and lastTo(-1, 'RM_ContactLog') == 'off', 'Stop tells every game')
local csv = read(contacts.file) or ''
check(csv:find('time_utc,lap,reported_by,touched,seen_by', 1, true), 'the CSV has its header')
check(csv:find(',Guest_B,Guest_C,both,120,80', 1, true), 'a contact both saw, with both damage figures')
check(csv:find(',Guest_B,Guest_D,one-sided,5,', 1, true), 'a one-sided one')
check(csv:find('unsupported', 1, true), 'and the game that could not tell')
local summary = false
for _, p in ipairs(printed) do
  if p:find('Contacts log (test): stopped', 1, true) and p:find('seen by both', 1, true) then summary = true end
end
check(summary, 'Stop prints how often both games agreed')
local before = contacts.stats.reports
RM_onContact(1, '{"other":"2-0","dmg":1}')
check(contacts.stats.reports == before, 'reports after Stop are ignored')

os.remove(contacts.file)
print = realPrint
print(string.format('contacts_test: %d checks, %d failed', checks, fails))
if fails > 0 then os.exit(1) end
