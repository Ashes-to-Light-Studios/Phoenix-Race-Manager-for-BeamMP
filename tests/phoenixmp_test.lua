-- Headless test of server/RaceManager/main.lua on PhoenixMP, whose server has three
-- functions BeamMP has not: GetPlayerAccount (the player's own key, for guests too),
-- IsPlayerAdmin and ConfirmPlayerName. What must hold:
--
--   * an admin of the server is signed in on join, without a password
--   * the password this ships with opens nothing there, and a changed one does
--   * a name somebody typed gives them no rights, listed or not
--   * signing in once, or an admin adding them, makes the name theirs
--   * a new key does not buy new guesses at the password
--
-- Run from the repo root: lua tests/phoenixmp_test.lua

local S = dofile('tests/lib/server.lua')({ [0] = 'Owner', [1] = 'Bob', [2] = 'Ann' })
local people = {
  [0] = { key = 'pmp-00', proven = true, admin = true, ip = '1.1.1.1' },
  [1] = { key = 'pmp-01', ip = '2.2.2.2' },
  [2] = { key = 'pmp-02', ip = '3.3.3.3' },
  [3] = { key = 'pmp-03', ip = '3.3.3.3' },
}
MP.IsPlayerGuest = function (pid) return not people[pid].proven end
MP.GetPlayerIdentifiers = function (pid)
  local p = people[pid]
  return p and { ip = p.ip, beammp = p.proven and p.key or nil }
end
MP.GetPlayerAccount = function (pid) return people[pid] and people[pid].key end
MP.IsPlayerAdmin = function (pid) return people[pid] ~= nil and people[pid].admin == true end
MP.ConfirmPlayerName = function (pid) people[pid].proven = true end

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function role(pid)
  RM_onRequestState(pid, '')
  local s = S.last('RM_Update', pid)
  return s and s.youAreAdmin == true and s.youRole or nil
end
local function login(pid, word)
  RM_onLogin(pid, '{"password":"' .. word .. '"}')
  return S.last('RM_LoginResult', pid)
end

S.boot()
for pid = 0, 2 do RM_onPlayerJoin(pid) end
check(role(0) == 'admin', 'an admin of the server is signed in')
check(role(1) == nil, 'nobody else is')

local shipped = S.data('config.json').adminPassword
check(type(shipped) == 'string' and shipped ~= '', 'config.json ships a password')
check(login(1, shipped).success ~= true and role(1) == nil, 'the shipped password opens nothing')

RM_onChangePassword(0, '{"password":"a-real-one"}')
check(login(1, 'a-real-one').success == true and role(1) == 'admin', 'one that was set does')
check(people[1].proven, 'and the name is theirs from then on')
RM_onPlayerDisconnect(1)
RM_onPlayerJoin(1)
check(role(1) == 'admin', 'so they are signed in the next time')

-- Listed, but whoever is called that now only typed it.
RM_onPlayerDisconnect(1)
people[1] = { key = 'pmp-99', ip = '4.4.4.4' }
RM_onPlayerJoin(1)
check(role(1) == nil, 'a typed name that is on the list gives nothing')

RM_onSetAccount(0, '{"name":"Ann","list":"moderators"}')
check(role(2) == 'moderator' and people[2].proven, 'an admin adding somebody here says who they are')

-- Five wrong ones, then the same person with a new key.
people[2].proven = false
for _ = 1, 5 do login(2, 'nope') end
S.connected[3] = 'Eve'
RM_onPlayerJoin(3)
check((login(3, 'a-real-one').wait or 0) > 0 and role(3) == nil, 'a new key at the same address is locked as well')

print(string.format('phoenixmp_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
