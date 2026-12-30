-- Headless test for THE LOBBY OVER AN EVENING: qualifying, a race and a derby run by
-- the real server plugin, and what lobby.lua makes of each thing it sends: the rules,
-- the results, an admin's buttons, and the return after an event.
-- Opening on a join, the garage and Join are lobby_test.
--
-- Run:  lua tests/lobby_event_test.lua

local check, done = dofile('tests/lib/check.lua')('lobby_event_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Bob', [2] = 'Cara' })
print = function () end
S.boot()
RM_onLogin(0, '{"password":"phoenix"}')
for pid = 0, 2 do RM_onPlayerJoin(pid) end

-- ---------------------------------------------------------------------------
-- One client's lobby, on the server's own payloads
-- ---------------------------------------------------------------------------
package.path = 'lua/ge/extensions/?.lua;' .. package.path
log = function () end
local at, went, shown, admin, pid = 'play', 0, nil, true, 0
guihooks = { trigger = function (_, p) shown = p end }
extensions = {
  ui_router = {
    getCurrent = function () return { request = { name = at } } end,
    navigate = function (name) at, went = name, went + 1; return { success = true } end,
  },
  ui_router_routeManager = { getRoute = function (name) return { name = name } end },
}
local derbyPhase, ran = 'idle', {}
local SERVER = {   -- each command as the client sends it
  startQualifying = 'RM_onStartQualifying', generateGrid = 'RM_onGenerateGrid',
  startCountdown = 'RM_onStartCountdown', startRace = 'RM_onStartRace', readyAll = 'RM_onReadyAll',
  endRace = 'RM_onEndRace', derbyFormUp = 'RM_onDerbyFormUp', derbyStart = 'RM_onDerbyStart',
  derbyReadyAll = 'RM_onDerbyReadyAll', derbyEnd = 'RM_onDerbyEnd',
}
local L = dofile('lua/ge/extensions/raceManager/lobby.lua')
L.init({
  welcome = function () end, inSession = function () return false end,
  derbyOn = function () return derbyPhase == 'forming' or derbyPhase == 'countdown' or derbyPhase == 'running' end,
  isAdmin = function () return admin end,
  command = function (name) ran[#ran + 1] = name; _G[SERVER[name]](0) end,
})
-- What the server sent since the last look, in its own order.
local seen = 0
local function sync()
  while seen < #S.sent do
    seen = seen + 1
    local e = S.sent[seen]
    if e.target == -1 or e.target == pid then
      if e.event == 'RM_Update' then e.payload.myPid = pid; L.lobbyState(e.payload)
      elseif e.event == 'RM_DerbyUpdate' then derbyPhase = e.payload.derbyPhase; L.lobbyDerby(e.payload) end
    end
  end
end
local function doc() sync(); return L.lobbyDoc(S.last('RM_Update')) end
local function frames(s) for _ = 1, s * 10 do L.lobbyUpdate(0.1) end end
local function rule(rows, label)
  for _, r in ipairs(rows) do if r.label == label then return r.value end end
end
local function button(id)
  local s = doc().start
  for _, b in ipairs(s and s.buttons or {}) do if b.id == id then return b end end
end
local function away() at = 'play'; L.lobbyGone() end   -- "Go to track"
local function mount() if at == 'phoenixLobby' then L.lobbyReady() end end
local function lights() for _ = 1, 10 do RM_CountdownTick() end end

L.lobbyOffer(); frames(4); mount()
check(at == 'phoenixLobby', 'the lobby opens')

-- ---------------------------------------------------------------------------
-- 1. The rules, as the server has them
-- ---------------------------------------------------------------------------
RM_onSetTotalLaps(0, '{"laps":2}')
local r = doc().rules
check(rule(r, 'Race') == '2 laps', 'the distance (got ' .. tostring(rule(r, 'Race')) .. ')')
check(rule(r, 'Qualifying') == 'No limit' and rule(r, 'Grid') == 'Fastest qualifier first', 'qualifying and the grid')
check(rule(r, 'Start') == 'Lights, cars held until GO', 'the start')
check(rule(r, 'Finish') == 'Closes 1 min after the first car', 'the finish countdown (got ' .. tostring(rule(r, 'Finish')) .. ')')
check(rule(r, 'Resets') == 'Unlimited, on the spot', 'resets')
check(rule(r, 'Joker lap') == nil and rule(r, 'Pit stops') == nil and rule(r, 'Leaving the track') == nil,
  'a rule that is off is not listed')
check(#doc().derby == 0, 'no arena: no derby rules')

-- ---------------------------------------------------------------------------
-- 2. An admin's buttons
-- ---------------------------------------------------------------------------
check(button('quali') and button('race') and button('derby'), 'an admin can start each of the three')
check(button('derby').off == true, 'but not a derby with no arena')
L.lobbyStart('derby')
check(#ran == 0, 'and pressing it anyway does nothing')
admin = false
check(doc().start == nil, 'a driver has no start buttons')
L.lobbyStart('race')
check(#ran == 0, 'nor a way round that')
admin = true

-- ---------------------------------------------------------------------------
-- 3. Qualifying, and back
-- ---------------------------------------------------------------------------
L.lobbyStart('quali'); sync()
check(S.last('RM_Update').phase == 'grid' and S.last('RM_Update').sessionKind == 'quali', 'Qualifying calls its grid')
check(doc().start.text == 'Ready 0/3' and button('go').off == true, 'nobody ready: counted, and no start yet')
RM_onSetReady(1, '{"ready":true}')
check(button('go').ask == 'Start without 2 drivers?', 'two not ready: it asks first')
RM_onSetReady(2, '{"ready":true}')
check(button('go').ask == 'Start without Admin?', 'one not ready: by name')
L.lobbyStart('all')
check(doc().start.text == 'Ready 3/3' and not button('all') and button('go').ask == nil, 'Ready All, and nothing left to ask')
L.lobbyStart('go')
check(S.last('RM_Update').phase == 'countdown' and at == 'play', 'Start Countdown: the lobby gets out of the way')
away(); lights(); sync()
check(doc().start == nil, 'nothing to start while it runs')
for p = 0, 2 do RM_onLap(p, '{"lapTime":100}') end        -- out laps
RM_onLap(1, '{"lapTime":61.5}'); RM_onLap(2, '{"lapTime":60.25}')
went = 0
RM_onEndRace(0); sync()
frames(4)
check(went == 0, 'the lobby lets the finish be seen')
frames(4); mount()
check(at == 'phoenixLobby', 'qualifying over: back to the lobby')
local res = shown.result
check(shown.news == true and res.title == 'Qualifying result', 'on its results')
check(#res.rows == 2 and res.rows[1].name == 'Cara' and res.rows[1].value == '1:00.250' and res.rows[2].pos == 2,
  'fastest first, and only those with a time')

-- ---------------------------------------------------------------------------
-- 4. A race, and back
-- ---------------------------------------------------------------------------
RM_onSetReadyCheck(0, '{"on":false}')
L.lobbyStart('race'); sync()
check(S.last('RM_Update').phase == 'grid' and shown.news == nil, 'Race calls the grid')
check(doc().start.text == 'Ready 3/3', 'with the ready check off, everyone is on it')
L.lobbyStart('off'); sync()
check(S.last('RM_Update').phase == 'waiting' and at == 'phoenixLobby', 'Call it off stands the field down')
check(shown.news == nil and shown.result.title == 'Qualifying result', 'with no new results to show')
L.lobbyStart('race'); sync(); L.lobbyStart('go'); away(); lights(); sync()
RM_Tick()
RM_onLap(1, '{"lapTime":62}'); RM_onLap(2, '{"lapTime":63}')
RM_Tick()
RM_onLap(1, '{"lapTime":59.5}'); RM_onLap(2, '{"lapTime":60}')
RM_onRetire(0)
for _ = 1, 100 do   -- the cool-down after the last car
  if S.last('RM_Update').phase == 'finished' then break end
  RM_Tick()
end
sync()
check(S.last('RM_Update').phase == 'finished', 'the race is over')
frames(8); mount()
check(at == 'phoenixLobby' and shown.news == true, 'back to the lobby, on the results')
res = shown.result
check(res.title == 'Race result' and #res.rows == 3, 'the race, everyone who started')
check(res.rows[1].name == 'Bob' and res.rows[1].pos == 1 and res.rows[1].value:find('^%d+:%d%d%.%d%d%d$'), 'the winner and their time')
check(res.rows[3].name == 'Admin' and res.rows[3].pos == nil and res.rows[3].value == 'DNF', 'a retirement has no place')
check(res.rows[3].me == true and not res.rows[1].me, 'this driver is marked')
check(res.note == 'Fastest lap: Bob, 0:59.500', 'the fastest lap (got ' .. tostring(res.note) .. ')')

-- ---------------------------------------------------------------------------
-- 5. A derby, and back
-- ---------------------------------------------------------------------------
RM_onDerbySetBoundaryMode(0, '{"mode":"rect","cx":0,"cy":0,"cz":0}')
RM_onDerbySetConfig(0, '{"mode":"dm","lives":3}')
r = doc().derby
check(rule(r, 'Derby') == 'Deathmatch, 3 lives' and rule(r, 'Stopped'):find('lose a life$')
  and rule(r, 'Out of bounds'):find('you are out$'), 'deathmatch: a stop costs a life, out of bounds is out')
RM_onDerbySetConfig(0, '{"mode":"lms"}')
r = doc().derby
check(rule(r, 'Derby') == 'Last man standing, one life', 'an arena: the derby rules are listed')
check((rule(r, 'Stopped') or ''):find('%ds and you are out$') and rule(r, 'Out of bounds'), 'and what puts a car out')
check(button('derby').off == nil and doc().start.text == 'Start an event', 'and one can be started')
RM_onSetReadyCheck(0, '{"on":true}')
L.lobbyStart('derby'); sync()
check(derbyPhase == 'forming' and doc().start.text == 'Ready 0/3', 'Derby forms it up')
L.lobbyStart('derbyAll')
check(doc().start.text == 'Ready 3/3', 'Ready All')
L.lobbyStart('derbyGo'); away()
for _ = 1, 5 do RM_DerbyCountdownTick() end
sync(); RM_DerbyTick(); RM_onDerbyDemolished(0)
for _ = 1, 65 do RM_DerbyTick() end
RM_onDerbyDemolished(2)
for _ = 1, 8 do RM_DerbyTick() end
sync()
check(derbyPhase == 'finished', 'the derby is over')
frames(8); mount()
check(at == 'phoenixLobby' and shown.news == true, 'back to the lobby, on the results')
res = shown.result
check(res.title == 'Derby result' and res.rows[1].name == 'Bob' and res.rows[1].note == 'Winner', 'the winner')
check(res.rows[2].name == 'Cara' and res.rows[2].value == '1:06' and res.rows[2].note == 'Demolished',
  'who went out, when and how (got ' .. tostring(res.rows[2].value) .. ', ' .. tostring(res.rows[2].note) .. ')')
RM_onRequestState(0); sync()
check(shown.result.title == 'Derby result', 'the race before it, still finished on the server, does not come back')

-- ---------------------------------------------------------------------------
-- 6. When it stays away
-- ---------------------------------------------------------------------------
RM_onDerbyEnd(0); sync(); away(); frames(60)
check(at == 'play', 'closed by hand, it stays closed until the next event')
RM_onSetReadyCheck(0, '{"on":false}')
RM_onGenerateGrid(0); sync(); RM_onEndRace(0); sync()
frames(2)
RM_onGenerateGrid(0); sync(); frames(10)
check(at == 'play', 'called again at once: it does not come up over the new grid')
RM_onEndRace(0); sync(); at = 'pause.system'; frames(50)
check(at == 'pause.system', 'a driver in a menu is left there')
at = 'play'; frames(10)
check(at == 'play', 'and not surprised by it much later')

done()
