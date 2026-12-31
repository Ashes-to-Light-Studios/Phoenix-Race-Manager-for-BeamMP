-- Headless test for THE LOBBY'S RACE SETUP: an admin's page of tracks, saved rules and
-- every race rule. The real server plugin answers lobbysetup.lua over the events the game
-- would carry, so a rule changed on the page is a rule changed on the server.
--
-- Run:  lua tests/lobby_setup_test.lua

local check, done = dofile('tests/lib/check.lua')('lobby_setup_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Bob', [2] = 'Cara' })
local printed = {}
print = function (s) printed[#printed + 1] = tostring(s) end
S.boot()
RM_onLogin(0, '{"password":"phoenix"}')
for pid = 0, 2 do RM_onPlayerJoin(pid) end
local rules, console = require('rules'), require('console')

-- ---------------------------------------------------------------------------
-- The admin's client
-- ---------------------------------------------------------------------------
package.path = 'lua/ge/extensions/?.lua;' .. package.path
local page, note, admin, loaded = nil, nil, true, nil
log = function () end
jsonDecode = function (t) return t end
guihooks = { trigger = function (e, p)
  if e == 'RaceManagerLobbySetup' then page = p elseif e == 'RaceManagerLobbyNote' then note = p.msg end
end }
-- What the client sends goes out as JSON; the server's stub reads it back.
local function encode(v)
  if type(v) == 'string' then return string.format('%q', v) end
  if type(v) ~= 'table' then return tostring(v) end
  local out = {}
  if #v > 0 then
    for i, x in ipairs(v) do out[i] = encode(x) end
    return '[' .. table.concat(out, ',') .. ']'
  end
  for k, x in pairs(v) do out[#out + 1] = '"' .. k .. '":' .. encode(x) end
  return '{' .. table.concat(out, ',') .. '}'
end
local EVENTS = { RM_Rules = 'RM_onRules', RM_RequestLayouts = 'RM_onRequestLayouts',
  RM_DerbyRequestLayouts = 'RM_onDerbyRequestLayouts' }
local setup = dofile('lua/ge/extensions/raceManager/lobbysetup.lua')
local TAKES = { RM_RuleSheet = setup.sheet, RM_Layouts = setup.layouts, RM_DerbyLayouts = setup.derbies }
local seen, sheets = #S.sent, 0
local function sync()
  while seen < #S.sent do
    seen = seen + 1
    local e = S.sent[seen]
    if e.target == -1 or e.target == 0 then
      if TAKES[e.event] then TAKES[e.event](e.payload) end
      if e.event == 'RM_RuleSheet' then sheets = sheets + 1 end
    end
  end
end
setup.init({
  isAdmin = function () return admin end,
  send = function (event, t) _G[EVENTS[event]](0, type(t) == 'table' and encode(t) or t); sync() end,
  loadTrack = function (name) loaded = 'track ' .. name end,
  loadArena = function (name) loaded = 'arena ' .. name end,
})
local function row(key)
  for _, g in ipairs(page.groups) do
    for _, r in ipairs(g.rows) do if r.key == key then return r, g end end
  end
end
local function set(key, v) note = nil; setup.rule(key, v) end

-- ---------------------------------------------------------------------------
-- Opening it
-- ---------------------------------------------------------------------------
admin = false
setup.open()
check(page == nil and sheets == 0, 'a driver has no setup page')
admin = true
setup.open()
check(sheets == 1 and page.ready and #page.groups == #console.GROUPS - 1, 'an admin gets every group but the server\'s own')
local total = 0
for _, g in ipairs(page.groups) do
  check(g.title and #g.rows > 0, g.id .. ' has a title and something in it')
  for _, r in ipairs(g.rows) do
    total = total + 1
    check(r.label ~= '' and r.hint ~= '' and r.v ~= nil, r.key .. ' has a name, a line on it and a value')
    if r.kind == 'pick' then
      local held = false
      for _, o in ipairs(r.options) do held = held or o.v == r.v end
      check(held, r.key .. ' is one of its own options')
    elseif r.kind == 'number' then
      check(r.lo < r.hi and r.step > 0, r.key .. ' has limits and a step')
    end
  end
end
check(total > 40 and total < #rules.SPEC, 'the rules that mean nothing now are left out (' .. total .. ' shown)')

-- Every name in the module's tables is a rule, and every option has the panel's word.
do
  local spec = {}
  for _, s in ipairs(rules.SPEC) do spec[s[1]] = s end
  for _, t in ipairs(setup.TABLES) do
    for key in pairs(t) do check(spec[key], 'lobbysetup.lua names ' .. key .. ', which is a rule') end
  end
  local picks = setup.TABLES[2]
  for key, s in pairs(spec) do
    if type(s[2]) == 'table' then
      local has = {}
      for _, p in ipairs(picks[key] or {}) do
        has[p[1]] = true
        check(s[2][p[1]], key .. ' has the option ' .. p[1])
        check(p[3] or p[1] == 'mph' or p[1] == 'kmh', key .. ': says what ' .. p[1] .. ' does')
        check(#p[2] <= 21, key .. ': "' .. p[2] .. '" fits between the arrows')
      end
      for k in pairs(s[2]) do check(has[k], key .. ': lobbysetup.lua has no word for ' .. k) end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Changing a rule
-- ---------------------------------------------------------------------------
set('totalLaps', 25)
check(rules.read('totalLaps') == 25 and row('totalLaps').v == 25, 'laps: set on the server, and back on the page')
check(printed[#printed]:find('totalLaps set to 25 by Admin', 1, true), 'the server log says who')
local n = sheets
rules.setOne('totalLaps', 12)
sync()
check(sheets == n + 1 and row('totalLaps').v == 12, 'changed by somebody else: on the page too')
set('totalLaps', 9999)
check(rules.read('totalLaps') == 12 and row('totalLaps').v == 12 and note and note:find('1 to 500', 1, true),
  'out of range: refused, and it says what it takes')

check(row('raceTimeLimit') == nil, 'a race to laps has no time to set')
set('raceMode', 'timed')
check(rules.read('raceMode') == 'timed' and row('raceTimeLimit').v == 20 and row('raceTimeLimit').unit == 'min',
  'a race to the clock gets a time to start from, in minutes')
check(row('totalLaps') == nil, 'and no laps')
set('raceTimeLimit', 45)
check(rules.read('raceTimeLimit') == 2700 and row('raceTimeLimit').v == 45, 'minutes here, seconds there')
set('raceMode', 'endurance')
check(rules.read('raceMode') == 'endurance' and rules.read('raceTimeLimit') == 2700 and row('totalLaps'),
  'endurance keeps the time, and has laps')
set('raceMode', 'laps')
check(rules.read('raceMode') == 'laps' and rules.read('raceTimeLimit') == 0, 'and back to laps')

check(row('jumpStartSeconds') == nil, 'a held grid cannot jump the start')
set('freeStart', true)
check(rules.read('freeStart') == true and row('jumpStartSeconds'), 'a free start can, so it can be set')
set('jumpStartSeconds', 7.5)
check(rules.read('jumpStartSeconds') == 7.5, 'half seconds')
set('freeStart', false)
check(rules.read('freeStart') == false and row('jumpStartSeconds') == nil, 'off again')
check(row('maxResets').low == 'Unlimited' and row('maxResets').v == row('maxResets').lo, 'the number that means unlimited says so')
set('maxResets', 3)
check(row('maxResets').v == 3, 'and any other is a number')
set('jokerEnabled', true)
check(rules.read('jokerEnabled') == false and row('jokerEnabled').v == false and note and note:find('Joker', 1, true),
  'no joker route on this track: it stays off and says why')
set('gridMode', 'heats')
check(rules.read('gridMode') == 'quali' and row('gridMode').v == 'quali' and note ~= nil, 'a grid from heats that were never run: refused')
set('gridMode', 'random')
check(row('gridMode').v == 'random' and #row('gridMode').options == 6, 'another grid order: taken')
note = nil
set('nope', 1)
check(note == nil, 'what is not a rule is not sent')
check(row('crashDamage') == nil, 'crash damage is only for a PhoenixMP server')

-- Somebody else's payload is not trusted.
for _, raw in ipairs({ '{"op":"set"}', '{"op":"set","set":5}', '{"op":"set","set":[5]}', '{"op":"set","set":[["totalLaps"]]}',
  '{"op":"set","set":[["totalLaps",{"a":1}]]}', '{"op":"set","set":[["phase","racing"]]}' }) do
  check(pcall(RM_onRules, 0, raw), 'survives ' .. raw)
end
check(rules.read('totalLaps') == 12 and rules.read('phase') ~= 'racing', 'and changes nothing')
RM_onRules(1, '{"op":"set","set":[["totalLaps",99]]}')
RM_onRules(1, '{"op":"sheet"}')
check(rules.read('totalLaps') == 12 and S.last('RM_RuleSheet', 1) == nil, 'a driver can neither read nor change them')

-- ---------------------------------------------------------------------------
-- Saved rules
-- ---------------------------------------------------------------------------
sync()
setup.saved('save', 'Friday')
check(page.sets[1] == 'Friday' and page.active == 'Friday' and note and note:find('Saved', 1, true), 'saved, and the one in force')
set('totalLaps', 30)
check(page.active == nil, 'changed since: not in force any more')
setup.saved('load', 'Friday')
check(rules.read('totalLaps') == 12 and page.active == 'Friday' and row('totalLaps').v == 12, 'loaded, and every rule with it')
setup.saved('defaults')
check(page.defaults and row('totalLaps').v == 5, 'the server\'s own rules')
setup.saved('delete', 'Friday')
check(page.sets[1] == 'Friday', 'deleting one is not on this page')

-- ---------------------------------------------------------------------------
-- Tracks and arenas, and what a session locks
-- ---------------------------------------------------------------------------
setup.layouts({ layouts = { { name = 'Oval', checkpoints = { {}, {} }, startPositions = { {} }, pits = {}, joker = { {} } },
  { name = 'Hill', checkpoints = { {} }, pointToPoint = true } } })
setup.derbies({ layouts = { { name = 'Bowl', startPositions = { {}, {} } } } })
setup.now('Oval', nil, false, false, nil)
check(page.tracks[1].on and page.tracks[1].detail == 'Circuit, 2 gates, 1 grid slot, joker lap', 'a track says what it has: ' .. page.tracks[1].detail)
check(not page.tracks[2].on and page.tracks[2].detail == 'Sprint stage, 1 gate', 'and what it is')
check(page.arenas[1].detail == '2 start slots', 'so does an arena')
setup.track('Hill')
check(loaded == 'track Hill', 'Load loads it')
setup.arena('Bowl')
check(loaded == 'arena Bowl', 'and an arena')
loaded = nil
setup.track('Nowhere')
check(loaded == nil, 'not one that is not on the list')
setup.now('Oval', nil, true, true, 'Night')
check(page.busy and page.running and page.loop:find('Night', 1, true), 'a session on: it says what waits, and names the loop')
setup.track('Hill')
check(loaded == nil, 'and no track changes under it')
check(row('totalLaps').off and not row('cautionSpeed').off, 'most rules wait, the caution speed does not')
local was = page
setup.now('Oval', nil, true, true, 'Night')
check(page == was, 'nothing moved: nothing drawn')

-- ---------------------------------------------------------------------------
-- Closing it
-- ---------------------------------------------------------------------------
setup.now('Oval', nil, false, false, nil)
setup.close()
n = sheets
rules.setOne('totalLaps', 8)
sync()
check(sheets == n, 'closed: the server stops sending')
setup.open()
check(row('totalLaps').v == 8, 'open again: as it is now')
RM_onLogout(0)
n = sheets
rules.setOne('totalLaps', 9)
sync()
check(sheets == n, 'logged out with it open: no more of it')

done()
