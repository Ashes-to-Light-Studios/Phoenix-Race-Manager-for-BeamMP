-- Headless test for ACCOUNT SIGN-IN in server/RaceManager/main.lua: config.json's
-- `admins` and `moderators`, BeamMP account names or ids, signed in on join
-- with no password. What must hold:
--
--   * the shipped config.json has both lists, empty
--   * a listed name (any case) or account id is signed in on join, at its tier,
--     and told so the way a password login is
--   * a guest is never signed in, even under a listed name
--   * the rights are real: a listed moderator runs the race and is refused the
--     admin tier's commands
--   * Log out holds until the player reconnects
--   * a hand edit counts from the next join with no restart, and a save made
--     by the server does not write over it
--   * turning the moderator login off signs every moderator out, and deletes
--     the listed names only when the admin says so
--   * a hot reload keeps listed accounts signed in
--   * a list that is not a list, and entries that are not names, are ignored
--   * a password login adds the account to its tier's list once, keeps hand
--     edits, never adds a guest, and never adds an admin to moderators
--   * the Admin panel adds, moves and removes names, full admins only, and
--     whoever is connected on that account changes tier at once
--
-- Run from the repo root: lua tests/account_role_test.lua

local connected = {}
-- BeamMP account ids by player name. A name not here is a guest.
local accounts  = { Phoenix = '1001', Ryder = '1002', Stranger = '1003', Casey = '1004' }
local lastState = {}     -- [pid] = the last targeted RM_Update
local logins    = {}     -- [pid] = the last RM_LoginResult
local denied    = {}     -- [pid] = RM_Denied count

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  GetPlayerIdentifiers = function (pid)
    local name = connected[pid]
    if not name then return nil end
    return { ip = '127.0.0.1', beammp = accounts[name] }
  end,
  IsPlayerGuest = function (pid)
    local name = connected[pid]
    return name ~= nil and accounts[name] == nil
  end,
  SendChatMessage = function () end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_Update' and target ~= -1 then lastState[target] = payload end
    if event == 'RM_LoginResult' then logins[target] = payload end
    if event == 'RM_Denied' then denied[target] = (denied[target] or 0) + 1 end
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/gridmap_v2/info.json' end,
}
-- Flat objects only, which is all this test sends.
local function jsonDecode(text)
  local body = tostring(text):gsub('"([%w_]+)"%s*:', '%1=')
  local f = load('return ' .. body, 'json', 't', {})
  local ok, v = pcall(f or function () end)
  return ok and v or {}
end
Util = { JsonEncode = function (t) return t end, JsonDecode = jsonDecode }

local function removeTree(path)
  if package.config:sub(1, 1) == '\\' then
    os.execute('rmdir /s /q "' .. path:gsub('/', '\\') .. '" 2>nul')
  else
    os.execute('rm -rf "' .. path .. '"')
  end
end
removeTree('Resources')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local CONFIG = 'Resources/Server/PhoenixRM Server/Data/config.json'
local function readConfig()
  local f = io.open(CONFIG, 'r')
  if not f then return nil end
  local text = f:read('*a')
  f:close()
  return text
end
-- Replace one top-level key's line in config.json, as an admin would.
local function editConfig(key, value)
  local text = assert(readConfig(), 'config.json exists')
  local out, n = text:gsub('\n(%s*)"' .. key .. '": [^\n]-(,?)\n', function (pad, comma)
    return '\n' .. pad .. '"' .. key .. '": ' .. value .. comma .. '\n'
  end, 1)
  assert(n == 1, 'config.json has ' .. key)
  local f = assert(io.open(CONFIG, 'w'))
  f:write(out)
  f:close()
end

local function boot()
  dofile('server/RaceManager/main.lua')
  onInit()
end
local function arrive(pid, name)
  connected[pid] = name
  logins[pid], lastState[pid] = nil, nil
  RM_onPlayerJoin(pid)
end
local function leave(pid)
  connected[pid] = nil
  RM_onPlayerDisconnect(pid)
end
-- What the server says this connection is, on its own state send.
local function roleOf(pid)
  lastState[pid] = nil
  RM_onRequestState(pid, '')
  local s = lastState[pid]
  if not s or s.youAreAdmin ~= true then return nil end
  return s.youRole
end
-- Run the race (either tier) and refuse a guest: total laps is one handler.
local laps = 3
local function canRunRace(pid)
  laps = laps + 1
  RM_onSetTotalLaps(pid, '{"laps":' .. laps .. '}')
  RM_onRequestState(99, '')
  return lastState[99] and lastState[99].totalLaps == laps
end

-- ===========================================================================
-- 1. The shipped file has both lists
-- ===========================================================================
boot()
local text = readConfig() or ''
check(text:find('"admins": []', 1, true) ~= nil, 'config.json ships an empty admins list')
check(text:find('"moderators": []', 1, true) ~= nil, 'and an empty moderators list')

-- ===========================================================================
-- 2. Listed by name and by id, at a restart
-- ===========================================================================
editConfig('admins', '["phoenix", "guest4471"]')
editConfig('moderators', '[1002]')
boot()
arrive(0, 'Phoenix')
check(logins[0] and logins[0].success == true and logins[0].role == 'admin',
  'a listed name is signed in on join as admin, any case, and told so')
check(roleOf(0) == 'admin', 'and its state says admin')
arrive(1, 'Ryder')
check(logins[1] and logins[1].role == 'moderator', 'a listed account id is signed in as moderator')
arrive(2, 'guest4471')
check(logins[2] == nil and roleOf(2) == nil, 'a guest under a listed name is not signed in')
arrive(3, 'Stranger')
check(roleOf(3) == nil, 'an account on neither list is not signed in')

-- ===========================================================================
-- 3. The rights are real
-- ===========================================================================
check(canRunRace(1), 'a listed moderator runs the race')
check(not canRunRace(2), 'a guest does not')
denied[1] = nil
RM_onChangePassword(1, '{"password":"newpass"}')
check(denied[1] == 1, 'a listed moderator is refused the admin tier')
check(canRunRace(0), 'a listed admin runs the race')

-- ===========================================================================
-- 4. Log out holds until a reconnect
-- ===========================================================================
RM_onLogout(0)
check(roleOf(0) == nil, 'Log out signs a listed admin out')
check(roleOf(0) == nil, 'and opening the panel again does not sign them back in')
leave(0)
arrive(0, 'Phoenix')
check(logins[0] and logins[0].role == 'admin', 'reconnecting signs them in again')

-- ===========================================================================
-- 5. A hand edit counts from the next join, and a save keeps it
-- ===========================================================================
editConfig('moderators', '[1002, "Stranger"]')
leave(3)
arrive(3, 'Stranger')
check(roleOf(3) == 'moderator', 'an account added by hand while the server runs counts on its next join')
editConfig('moderators', '[1002, "Stranger", "1004"]')
RM_onChangePassword(0, '{"password":"phoenix2"}')
text = readConfig() or ''
check(text:find('"adminPassword": "phoenix2"', 1, true) ~= nil, 'the server saved config.json')
check(text:find('"1004"', 1, true) ~= nil, 'and kept the account added by hand since it booted')
arrive(4, 'Casey')
check(roleOf(4) == 'moderator', 'which signs in on its join')

-- ===========================================================================
-- 6. The moderator login off: every moderator out, and the names when asked
-- ===========================================================================
roleOf(0)
local named = lastState[0] and lastState[0].modAccounts or {}
check(#named == 3 and named[2] == 'Stranger', 'a full admin is sent the listed moderators, to ask about')
roleOf(1)
check(lastState[1] and lastState[1].modAccounts == nil, 'a moderator is not')
RM_onLogin(2, '{"password":"phoenix2"}')
check(roleOf(2) == 'admin', 'a guest can still log in with the password')
RM_onChangePassword(0, '{"password":"modpass","role":"moderator"}')
RM_onLogin(2, '{"password":"modpass"}')
check(roleOf(2) == 'moderator', 'and with the moderator password')

-- Log out, keep the names.
RM_onChangePassword(0, '{"password":"","role":"moderator"}')
check(roleOf(2) == nil, 'turning the moderator login off signs out a password moderator')
check(logins[1] and logins[1].lapsed == true, 'and a listed one, told their login lapsed')
check(roleOf(1) == nil and not canRunRace(1), 'who stays out')
check((readConfig() or ''):find('"Stranger"', 1, true) ~= nil, 'kept names stay in config.json')
leave(1)
arrive(1, 'Ryder')
check(roleOf(1) == 'moderator', 'and a kept name is signed in again on reconnect')

-- Log out and delete the names.
RM_onChangePassword(0, '{"password":"","role":"moderator","dropListed":true}')
check(roleOf(1) == nil and roleOf(3) == nil and roleOf(4) == nil,
  'log out and delete: every listed moderator is out')
text = readConfig() or ''
check(text:find('"moderators": []', 1, true) ~= nil, 'and the names are gone from config.json')
check(text:find('"admins": ["phoenix", "guest4471"]', 1, true) ~= nil, 'the admins list is untouched')
leave(3)
arrive(3, 'Stranger')
check(roleOf(3) == nil, 'a deleted name is not signed in on reconnect')
roleOf(0)
check(lastState[0] and #(lastState[0].modAccounts or { 1 }) == 0, 'and the admin is sent the empty list')
check(roleOf(0) == 'admin', 'the admin who did it is still signed in')
editConfig('moderators', '[1002]')

-- ===========================================================================
-- 7. A hot reload keeps listed accounts signed in
-- ===========================================================================
logins[0] = nil
boot()
check(roleOf(0) == 'admin' and roleOf(1) == 'moderator', 'a hot reload keeps listed accounts signed in')
check(logins[0] == nil, 'without telling them again')
check(roleOf(2) == nil, 'and a password login is gone, as before')

-- ===========================================================================
-- 8. What is ignored
-- ===========================================================================
editConfig('admins', '"Phoenix"')
editConfig('moderators', '[true, "", 3.5, "  Ryder  "]')
boot()
leave(0); leave(1)
arrive(0, 'Phoenix')
check(roleOf(0) == nil, 'an admins value that is not a list signs nobody in')
arrive(1, 'Ryder')
check(roleOf(1) == 'moderator', 'entries that are not names are skipped, and names are trimmed')
text = readConfig() or ''
check(text:find('"moderators": ["Ryder"]', 1, true) ~= nil, 'and the file is rewritten with the clean list')

-- ===========================================================================
-- 9. A password login lists the account
-- ===========================================================================
editConfig('admins', '[]')
editConfig('moderators', '[]')
editConfig('adminPassword', '"adm"')
editConfig('moderatorPassword', '"mod"')
boot()
leave(0); leave(1); leave(2); leave(3)
arrive(0, 'Phoenix')
check(roleOf(0) == nil, 'an unlisted account joins signed out')
editConfig('moderators', '["Casey"]')
RM_onLogin(0, '{"password":"adm"}')
text = readConfig() or ''
check(text:find('"admins": ["Phoenix"]', 1, true) ~= nil, 'an admin password login adds the account name to admins')
check(text:find('"moderators": ["Casey"]', 1, true) ~= nil, 'and keeps a hand edit made since boot')
RM_onLogout(0)
RM_onLogin(0, '{"password":"adm"}')
check(select(2, (readConfig() or ''):gsub('"Phoenix"', '')) == 1, 'a second login does not add it twice')
leave(0)
arrive(0, 'Phoenix')
check(logins[0] and logins[0].role == 'admin', 'and the account is signed in on its next join')
RM_onLogout(0)
RM_onLogin(0, '{"password":"mod"}')
check((readConfig() or ''):find('"moderators": ["Casey"]', 1, true) ~= nil,
  'a listed admin logging in with the moderator password is not added to moderators')
arrive(1, 'Ryder')
RM_onLogin(1, '{"password":"mod"}')
check((readConfig() or ''):find('"moderators": ["Casey", "Ryder"]', 1, true) ~= nil,
  'a moderator password login adds the account to moderators')
arrive(2, 'guest4471')
RM_onLogin(2, '{"password":"adm"}')
check(roleOf(2) == 'admin', 'a guest still logs in with the password')
check((readConfig() or ''):find('guest4471', 1, true) == nil, 'but is never added to a list')
arrive(3, 'Stranger')
RM_onLogin(3, '{"password":"wrong"}')
check((readConfig() or ''):find('Stranger', 1, true) == nil, 'a failed login adds nothing')

-- ===========================================================================
-- 10. The Admin panel's lists
-- ===========================================================================
editConfig('admins', '["Phoenix"]')
editConfig('moderators', '[]')
boot()
leave(0); leave(1); leave(2); leave(3); leave(4)
arrive(0, 'Phoenix')
arrive(1, 'Ryder')
RM_onLogin(1, '{"password":"mod"}')
arrive(3, 'Stranger')
denied[1] = nil
RM_onSetAccount(1, '{"name":"Stranger","list":"admins"}')
check(denied[1] == 1 and roleOf(3) == nil, 'a moderator cannot add to the lists')
check((readConfig() or ''):find('Stranger', 1, true) == nil, 'and nothing is written')
roleOf(0)
local s = lastState[0] or {}
check(s.adminAccounts and s.adminAccounts[1] == 'Phoenix' and #s.adminAccounts == 1,
  'a full admin is sent the admins list')
roleOf(1)
check(lastState[1] and lastState[1].adminAccounts == nil, 'a moderator is not')

RM_onSetAccount(0, '{"name":"Stranger","list":"moderators"}')
check((readConfig() or ''):find('"moderators": ["Ryder", "Stranger"]', 1, true) ~= nil,
  'Add Moderator writes the name to config.json')
check(roleOf(3) == 'moderator' and logins[3] and logins[3].role == 'moderator',
  'and a player connected on that account is signed in now, and told')
RM_onSetAccount(0, '{"name":"stranger","list":"admins"}')
text = readConfig() or ''
check(text:find('"admins": ["Phoenix", "stranger"]', 1, true) ~= nil
  and text:find('"moderators": ["Ryder"]', 1, true) ~= nil,
  'Add Admin moves a moderator to admins, any case')
check(roleOf(3) == 'admin', 'and promotes them now')
RM_onSetAccount(0, '{"name":"Stranger","list":"moderators"}')
check(roleOf(3) == 'moderator', 'moving an admin to moderators demotes them now')
RM_onSetAccount(0, '{"name":"STRANGER","list":"moderators","remove":true}')
check((readConfig() or ''):find('"moderators": ["Ryder"]', 1, true) ~= nil, 'remove matches any case')
check(roleOf(3) == nil and logins[3] and logins[3].lapsed == true, 'and logs them out now')
RM_onSetAccount(0, '{"name":"Phoenix","list":"admins","remove":true}')
check((readConfig() or ''):find('"admins": []', 1, true) ~= nil, 'an admin can remove themselves')
check(roleOf(0) == 'admin', 'and stays signed in for this connection')
RM_onSetAccount(0, '{"name":"1004","list":"moderators"}')
arrive(4, 'Casey')
check(roleOf(4) == 'moderator', 'an account id added from the panel signs in on join')
text = readConfig() or ''
RM_onSetAccount(0, '{"name":"a/b","list":"admins"}')
RM_onSetAccount(0, '{"name":"Ryder","list":"owners"}')
RM_onSetAccount(0, '{"name":"Nobody","list":"admins","remove":true}')
check(readConfig() == text, 'a bad name, an unknown list and removing someone not listed change nothing')

removeTree('Resources')
print(string.format('account_role_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
