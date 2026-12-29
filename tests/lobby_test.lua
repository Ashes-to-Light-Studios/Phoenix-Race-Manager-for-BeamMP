-- Headless test for THE LOBBY: lua/ge/extensions/raceManager/lobby.lua and the
-- page it opens, ui/ui-vue/mods/PhoenixRM.
--
-- Pinned: it opens once per join, only from the track, and whatever stops it the
-- driver gets the welcome splash instead of a blank page. The page and the module
-- agree on every name they call each other by, and the page is in the client zip.
--
-- Run from the repo root: lua5.3 tests/lobby_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function read(path)
  local f = assert(io.open(path, 'rb'), 'cannot open ' .. path)
  local s = f:read('*a'); f:close(); return s
end

-- ---------------------------------------------------------------------------
-- Stubs: the game's router, and the UI
-- ---------------------------------------------------------------------------
local at, known, went, hooks, refuse, welcomes, inSession, derbyOn
log = function () end
guihooks = { trigger = function (e, p) hooks[#hooks + 1] = { event = e, payload = p } end }
local uiRouter = {
  getCurrent = function () return at and { request = { name = at } } or nil end,
  navigate = function (name)
    went[#went + 1] = name
    if refuse then return { success = false, reason = refuse } end
    at = name
    return { success = true }
  end,
}
local routeManager = {
  getRoute = function (name) return known and name == 'phoenixLobby' and { name = name } or nil end,
}

local L = dofile('lua/ge/extensions/raceManager/lobby.lua')
L.init({
  welcome = function () welcomes = welcomes + 1 end,
  inSession = function () return inSession end,
  derbyOn = function () return derbyOn end,
})

local function join()
  at, known, went, hooks, refuse, welcomes = 'play', true, {}, {}, nil, 0
  inSession, derbyOn = false, false
  extensions = { ui_router = uiRouter, ui_router_routeManager = routeManager }
  L.lobbyReset()
  L.lobbyOffer()
end
local function run(seconds)
  for _ = 1, seconds * 10 do L.lobbyUpdate(0.1) end
end

-- ---------------------------------------------------------------------------
-- Opening
-- ---------------------------------------------------------------------------
join()
run(1)
check(#went == 0, 'it lets the join settle first')
run(3)
check(#went == 1 and went[1] == 'phoenixLobby', 'it opens by itself on the track')
check(welcomes == 0, 'the splash waits for it')
L.lobbyReady()
check(hooks[#hooks].event == 'RaceManagerLobby', 'the page is sent the lobby as it mounts')
run(30)
check(#went == 1 and at == 'phoenixLobby', 'and it stays open')
L.lobbyClose()
L.lobbyGone()
check(at == 'play', 'the button goes back to the track')
check(welcomes == 1, 'the splash comes after it')
L.lobbyOffer()
run(30)
check(#went == 2, 'a second state reply in the same join does not open it again')
L.lobbyShow(); L.lobbyReady(); L.lobbyGone()
check(welcomes == 1, 'opened by hand, it owes no second splash')

join()
at = 'loading'
run(5)
check(#went == 0, 'never over a loading screen')
at = 'pause'
run(5)
check(#went == 0, 'nor over a menu')
at = 'play'
run(3)
check(went[1] == 'phoenixLobby', 'but once back on the track')

join()
known = false
run(5)
known = true
run(3)
check(went[1] == 'phoenixLobby', 'a page the game takes late still opens')

-- ---------------------------------------------------------------------------
-- Not opening: always the splash, once, and never a blank page
-- ---------------------------------------------------------------------------
local function fellBack(msg, why)
  check(welcomes == 1, msg .. ': the splash instead')
  local s = L.lobbyStatus()
  check(s.stage == 'closed' and tostring(s.why):find(why, 1, true), msg .. ': lobbyStatus says why (' .. tostring(s.why) .. ')')
  run(60)
  check(welcomes == 1, msg .. ': and only once')
end

join()
known = false
run(21)
check(#went == 0, 'no page: nothing opened')
fellBack('no page', 'not registered')

join()
at = 'pause'
run(21)
fellBack('left in a menu', 'pause')

join()
refuse = 'guard_blocked_exit'
run(4)
fellBack('refused by the router', 'guard_blocked_exit')

join()
run(4)
check(at == 'phoenixLobby', 'opened, but the page never reports in')
run(6)
check(at == 'play', 'a page that never mounts: back on the track')
fellBack('never mounted', 'did not load')

join()
inSession = true
run(4)
check(#went == 0, 'a driver put back in a race is not covered up')
fellBack('in a session', 'in a session')

extensions, welcomes = {}, 0
L.lobbyReset()
L.lobbyOffer()
fellBack('an older game', 'no UI router')

-- ---------------------------------------------------------------------------
-- What it shows
-- ---------------------------------------------------------------------------
join()
local doc = L.lobbyDoc({ phase = 'grid', layoutName = 'Oval', myPid = 2, drivers = {
  { id = 1, name = 'Ann', status = 'gridded', number = 7 },
  { id = 2, name = 'guest1', alias = 'Bob', status = 'called' },
  { id = 3, name = 'Cy', status = 'waiting', noCar = true },
  { id = 4, name = 'Di', status = 'waiting', noCar = true, adminEntry = true },
  { id = 5, name = 'Ed', status = 'waiting', spectating = true },
  { id = 6, name = 'Flo', status = 'finished', away = true },
} })
local tags = {}
for _, p in ipairs(doc.players) do tags[p.name] = p.tag end
check(doc.count == 5 and tags.Flo == nil, 'a driver who left the server is not in the lobby')
check(tags.Ann == 'READY' and tags.Bob == 'NOT READY', 'ready and not ready')
check(tags.Cy == 'NO CAR' and tags.Di == 'IN CAR', 'no car, unless an admin added them')
check(tags.Ed == 'WATCHING', 'watching')
check(doc.players[2].me == true and doc.players[1].me == nil, 'this driver is marked')
check(doc.track == 'Oval' and doc.phase == 'Grid Locked', 'the track and the phase')
derbyOn = true
check(L.lobbyDoc({ phase = 'waiting' }).phase == 'Demo derby', 'a derby is not "Waiting"')
check(#L.lobbyDoc(nil).players == 0, 'nothing from the server yet: an empty list')

hooks = {}
L.lobbyState({ drivers = {} })
check(#hooks == 0, 'closed, nothing is pushed')

-- ---------------------------------------------------------------------------
-- The page: the names it shares with the module, and its place in the zip
-- ---------------------------------------------------------------------------
local DIR = 'ui/ui-vue/mods/PhoenixRM'
local index, page = read(DIR .. '/index.js'), read(DIR .. '/Lobby.vue')
check(index:find('name: "' .. L.ROUTE .. '"', 1, true), 'index.js registers the page lobby.lua opens')
check(page:find('"RaceManagerLobby"', 1, true), 'the page listens for what lobby.lua sends')
local main, called = read('lua/ge/extensions/raceManager.lua'), 0
for name in page:gmatch('call%("([%w_]+)"%)') do
  called = called + 1
  check(type(L[name]) == 'function', 'the page calls ' .. name .. ', which lobby.lua has')
  check(main:find("'" .. name .. "'", 1, true), name .. ' is on the extension')
end
check(called == 3, 'the page reports in, reports out and closes')

-- deploy.py packs by folder and by extension: missing either, the page is simply
-- not there in game.
local deploy = read('tools/deploy.py')
check(deploy:find("'" .. DIR .. "'", 1, true), 'its folder is in the client zip')
check(deploy:find("'.vue'", 1, true), 'and so are .vue files')

print(string.format('lobby_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
