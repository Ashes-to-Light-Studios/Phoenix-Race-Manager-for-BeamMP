-- Headless test for the login lockout and the default password warning, in
-- server/RaceManager/main.lua.
--
--   * five wrong passwords lock the login, for longer each time, to a ceiling
--   * while locked the RIGHT password is refused too, or it is a free guess
--   * reconnecting does not start the count again: an account and a guest's
--     address are remembered, a session id is not trusted
--   * somebody with an account is never locked out by a guest on their address
--   * an address reaches no console line, no chat line and no file
--   * a full admin, and nobody else, is told the password is still the default
--
-- Run from the repo root: lua tests/login_lock_test.lua

local realPrint = print   -- the server's own lines are collected below
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; realPrint('FAIL: ' .. msg) end
end

local clock = 1000000
os.time = function () return clock end

-- 1 owner (account), 2 and 3 guests on one address, 4 an account on it too.
local connected = { [1] = 'Owner', [2] = 'guest1', [3] = 'guest2', [4] = 'Director', [5] = 'Nobody' }
local ids = {
  [1] = { beammp = '1001', ip = '10.0.0.1' },
  [2] = { ip = '203.0.113.9' },
  [3] = { ip = '203.0.113.9' },
  [4] = { beammp = '1004', ip = '203.0.113.9' },
}
local sent, chat, lines = {}, {}, {}
print = function (...) lines[#lines + 1] = table.concat({ ... }, ' ') end

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  GetPlayerIdentifiers = function (pid) return ids[pid] end,
  IsPlayerGuest = function (pid) return not (ids[pid] and ids[pid].beammp) end,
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
  RemoveVehicle = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/gridmap_v2/info.json' end,
}
Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local f = load('return ' .. s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}'))
    if not f then error('json: parse failed', 0) end
    return f()
  end,
}

local function last(event, target)
  for i = #sent, 1, -1 do
    if sent[i].event == event and sent[i].target == target then return sent[i].payload end
  end
end
local function said(needle, target)
  for _, c in ipairs(chat) do
    if (target == nil or c.target == target) and c.msg:find(needle, 1, true) then return true end
  end
  return false
end
local function printed(needle)
  for _, l in ipairs(lines) do if l:find(needle, 1, true) then return true end end
  return false
end
local function login(pid, password)
  RM_onLogin(pid, '{"password":"' .. password .. '"}')
  return last('RM_LoginResult', pid)
end
local function miss(pid, n)
  local r
  for _ = 1, n do r = login(pid, 'guess') end
  return r
end

dofile('server/RaceManager/main.lua')
onInit()
for pid in pairs(connected) do RM_onPlayerJoin(pid) end

-- ---------------------------------------------------------------------------
-- 1. The default password: the console and a full admin hear of it
-- ---------------------------------------------------------------------------
check(printed('default admin password'), 'the server console says so at boot')
check(login(1, 'phoenix').success == true, 'the shipped password logs in')
check(said('default admin password', 1), 'and the admin is told in chat')
check((last('RM_Update', 1).defaultPassword or {}).on == true, 'and on their panel')
for _, s in ipairs(sent) do
  if s.event == 'RM_Update' and s.target ~= 1 then
    check(s.payload.defaultPassword == nil, 'nobody else is sent it')
  end
end
RM_onChangePassword(1, '{"password":"tuesday","role":"moderator"}')
check(login(4, 'tuesday').role == 'moderator', 'a moderator logs in')
check(last('RM_Update', 4).defaultPassword == nil, 'and is not told the admin password is the default')
check(not said('default admin password', 4), 'in chat either')
RM_onLogout(4)
check(login(3, 'phoenix').role == 'admin' and last('RM_Update', 3).defaultPassword.on == true,
  'a second admin is told as well')
RM_onChangePassword(1, '{"password":"secret"}')
local d = last('RM_Update', 1).defaultPassword
check(d ~= nil and d.on == false, 'a new password takes the warning down at once')
d = last('RM_Update', 3).defaultPassword
check(d ~= nil and d.on == false, 'and on the panel of an admin who did not change it')
RM_onLogout(3)

-- ---------------------------------------------------------------------------
-- 2. Fewer than five is a typo
-- ---------------------------------------------------------------------------
check(miss(2, 4).wait == nil, 'four wrong passwords lock nothing')
check(login(2, 'secret').success == true, 'and the right one still logs in')
RM_onLogout(2)
check(miss(2, 4).wait == nil, 'a login clears the count')
for _ = 1, 10 do login(2, '') end
check(login(2, '').wait == nil, 'an empty box is not a guess')

-- ---------------------------------------------------------------------------
-- 3. The fifth locks it
-- ---------------------------------------------------------------------------
chat = {}
local r = miss(2, 1)
check(r.success == false and r.wait == 60, 'the fifth locks the login for a minute')
check(said('locked for guest1', 1), 'race control is told who')
check(not said('locked for', 3), 'and drivers are not')
clock = clock + 20
r = login(2, 'secret')
check(r.success == false and r.wait == 40, 'the RIGHT password is refused, with the time left')
local before = #lines
miss(2, 50)
check(last('RM_LoginResult', 2).wait == 40, 'guessing on does not make it longer')
check(#lines == before, 'nor fill the console')

-- Reconnecting: a new session id on the same address.
check(login(3, 'secret').wait == 40, 'a guest who comes back on a new id is still locked out')
-- The same address, but a BeamMP account of their own.
check(login(4, 'tuesday').success == true, 'an account on that address is not locked out by the guest')
RM_onLogout(4)

-- ---------------------------------------------------------------------------
-- 4. Longer each time, to a ceiling, and forgotten in the end
-- ---------------------------------------------------------------------------
clock = clock + 41
local waits = {}
for _ = 1, 5 do
  local w = miss(2, 5).wait
  waits[#waits + 1] = tostring(w)
  clock = clock + w + 1
end
check(table.concat(waits, ' ') == '120 240 480 900 900',
  'each lock is twice the last, up to 15 minutes: ' .. table.concat(waits, ' '))
check(login(2, 'secret').success == true, 'once it is over the right password works')
RM_onLogout(2)
check(miss(2, 5).wait == 60, 'and a login starts the ladder over')
clock = clock + 60 + 1801
check(miss(2, 5).wait == 60, 'so does half an hour without a wrong password')
clock = clock + 61

-- An account is followed to another address.
check(miss(4, 5).wait == 60, 'an account is locked out too')
ids[4] = { beammp = '1004', ip = '198.51.100.7' }
RM_onPlayerDisconnect(4); RM_onPlayerJoin(4)
check(login(4, 'tuesday').wait == 60, 'and changing address does not get round it')

-- No identifiers at all (an old BeamMP server): by session id, for that
-- connection only.
check(miss(5, 5).wait == 60, 'with nothing to tell a player by, the connection is locked')
RM_onPlayerDisconnect(5); RM_onPlayerJoin(5)
check(login(5, 'secret').success == true, 'and the next player on that id is not')

-- ---------------------------------------------------------------------------
-- 5. No address leaves memory
-- ---------------------------------------------------------------------------
for _, ip in ipairs({ '203.0.113.9', '10.0.0.1', '198.51.100.7' }) do
  check(not printed(ip), 'an address is never printed')
  check(not said(ip), 'nor put in chat')
end
local f = io.open('Resources/Server/PhoenixRM Server/Data/config.json', 'r')
local text = f and f:read('*a') or ''
if f then f:close() end
check(text ~= '' and not text:find('203.0.113.9', 1, true), 'nor saved')

print = realPrint
if fails == 0 then
  print('login_lock_test: ' .. checks .. ' checks, 0 failures')
else
  print('login_lock_test: ' .. fails .. ' FAILURES of ' .. checks .. ' checks')
  os.exit(1)
end
