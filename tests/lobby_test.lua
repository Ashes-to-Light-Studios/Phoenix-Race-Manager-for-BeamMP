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
local at, known, went, hooks, refuse, welcomes, inSession, derbyOn, asked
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
  joinField = function () asked[#asked + 1] = 'field' end,
  joinGrid = function () asked[#asked + 1] = 'grid' end,
  takeCar = function (i) asked[#asked + 1] = 'car ' .. tostring(i) end,
})

local function join()
  at, known, went, hooks, refuse, welcomes = 'play', true, {}, {}, nil, 0
  inSession, derbyOn, asked = false, false, {}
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
run(41)
check(#went == 0, 'no page: nothing opened')
fellBack('no page', 'not registered')

join()
at = 'pause'
run(41)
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
-- The garage
-- ---------------------------------------------------------------------------
local function openUp()
  join(); run(4); L.lobbyReady(); hooks = {}
end
local function last() return hooks[#hooks] and hooks[#hooks].payload end

openUp()
check(#L.lobbyDoc({}).cars == 0 and L.lobbyDoc({}).locked == nil, 'no garage sent yet: an empty list')
L.lobbyGarage({ boot = 1, seq = 4, garageEnforce = true, garage = {
  { model = 'covet', label = 'Rookie Covet', class = 'Rookie', spawn = true },
  { model = 'pessima', label = 'No stored car' },
  { model = 'etki', label = 'Banger I-Series', class = '', spawn = true },
} })
local g = last()
check(g and #g.cars == 2, 'the list shows as it arrives, without a car nobody can take')
check(g.cars[2].index == 3 and g.cars[2].label == 'Banger I-Series', "a car keeps the server's number for it")
check(g.cars[1].class == 'Rookie' and g.cars[2].class == nil, 'its class, where it has one')
check(g.locked == true and g.canTake == true, 'enforced, and there to take')
L.lobbyGarage({ boot = 1, seq = 3, garage = {} })
check(#L.lobbyDoc({}).cars == 2, 'an older list arriving late is dropped')
L.lobbyGarage({ boot = 2, seq = 0, garage = {} })
check(#L.lobbyDoc({}).cars == 0, 'but not one from a server that restarted')
L.lobbyTake(3)
check(asked[1] == 'car 3', 'Take asks for that car')
inSession, asked = true, {}
L.lobbyTake(3)
check(#asked == 0 and L.lobbyDoc({}).canTake == nil, 'no swapping cars in a session')

-- ---------------------------------------------------------------------------
-- Join
-- ---------------------------------------------------------------------------
-- What the driver is told, whether there is a button, and what it asks for.
local function stand(msg, row, more, words, wants)
  asked = {}
  row.id = 1
  local data = { phase = 'waiting', myPid = 1, drivers = { row } }
  for k, v in pairs(more) do data[k] = v end
  L.lobbyState(data)
  local d = last()
  check(d.you:find(words, 1, true), msg .. ': says so (' .. d.you .. ')')
  check((d.join == true) == (wants ~= nil), msg .. (wants and ': Join' or ': no Join'))
  L.lobbyJoin()
  check(asked[1] == wants, msg .. ': the press asks for ' .. tostring(wants))
end
openUp()
stand('watching', { spectating = true }, {}, 'You are watching', 'field')
stand('watching a race', { spectating = true }, { phase = 'racing' }, 'when it ends', nil)
stand('an event loop', { spectating = true }, { phase = 'racing', loop = { name = 'Friday' } }, '"Friday"', 'field')
stand('left off the grid', { status = 'waiting' }, { phase = 'grid', myJoinable = true }, 'formed without you', 'grid')
stand('no car', { noCar = true }, {}, 'Spawn a car', nil)
L.lobbyGarage({ boot = 1, seq = 1, garage = { { model = 'covet', spawn = true } } })
stand('no car, but a garage', { noCar = true }, {}, 'Take a car', nil)
stand('in', { status = 'waiting' }, {}, 'next session', nil)
L.lobbyState({ drivers = {} })
check(last().you == '' and last().join == nil, 'not on the list yet: nothing is claimed')

-- ---------------------------------------------------------------------------
-- Getting out of the way
-- ---------------------------------------------------------------------------
openUp()
run(2)
check(at == 'phoenixLobby', 'open, with nothing on')
inSession = true
run(1)
check(at == 'play', 'called to a grid: closed, so Ready and the lights can be seen')

join(); inSession = true
L.lobbyShow(); L.lobbyReady(); run(5)
check(at == 'phoenixLobby', 'opened by hand during a session, it stays')
inSession = false; run(1); inSession = true; run(1)
check(at == 'play', 'until the next one')

join(); run(4); inSession = true
L.lobbyReady(); run(1)
check(at == 'play', 'called while the page was loading: closed all the same')

openUp(); run(1); hooks, derbyOn = {}, true
run(1)
check(#hooks == 1 and last().phase == 'Demo derby', 'a derby starting is shown, once')

-- ---------------------------------------------------------------------------
-- The page: the names it shares with the module, and its place in the zip
-- ---------------------------------------------------------------------------
local DIR = 'ui/ui-vue/mods/PhoenixRM'
local index, page = read(DIR .. '/index.js'), read(DIR .. '/Lobby.vue')
check(index:find('name: "' .. L.ROUTE .. '"', 1, true), 'index.js registers the page lobby.lua opens')
check(page:find('"RaceManagerLobby"', 1, true), 'the page listens for what lobby.lua sends')
check(index:find('uiApps: { shown: true }', 1, true), "the HUD apps stay on: BeamMP's throw while they are hidden")
local main, called = read('lua/ge/extensions/raceManager.lua'), 0
for name in page:gmatch('call%(["\']([%w_]+)') do
  called = called + 1
  check(type(L[name]) == 'function', 'the page calls ' .. name .. ', which lobby.lua has')
  check(main:find("'" .. name .. "'", 1, true), name .. ' is on the extension')
end
check(called == 5, 'the page reports in and out, joins, takes a car and closes')

-- deploy.py packs by folder and by extension: missing either, the page is simply
-- not there in game.
local deploy = read('tools/deploy.py')
check(deploy:find("'" .. DIR .. "'", 1, true), 'its folder is in the client zip')
check(deploy:find("'.vue'", 1, true), 'and so are .vue files')

-- ---------------------------------------------------------------------------
-- In the real client: its own state, and what goes to the server
-- ---------------------------------------------------------------------------
do
  extensions = nil
  local car = dofile('tests/lib/client.lua')
  local RM = car.RM
  extensions = { ui_router = uiRouter, ui_router_routeManager = routeManager }
  at, went, refuse = 'play', {}, nil
  local function state(row, more)
    row.id = 1
    local d = { rmProtocol = 2, phase = 'waiting', drivers = { row } }
    for k, v in pairs(more or {}) do d[k] = v end
    car.handlers.RM_Update(d)
  end
  local function shown()
    for i = #car.hooks, 1, -1 do
      if car.hooks[i].event == 'RaceManagerLobby' then return car.hooks[i].payload end
    end
  end
  local function sent(event)
    for i = #car.sent, 1, -1 do if car.sent[i].event == event then return car.sent[i].payload end end
  end
  local function frames(s) for _ = 1, s * 10 do RM.onUpdate(0.1) end end

  state({ status = 'waiting', spectating = true }, { youAreAdmin = false, youSpectating = true })
  frames(4)
  check(at == 'phoenixLobby', 'client: the first state reply opens it')
  RM.lobbyReady()
  car.handlers.RM_Garage({ rmProtocol = 2, boot = 1, seq = 1,
    garage = { { model = 'covet', label = 'Covet', spawn = true } } })
  check(shown() and #shown().cars == 1, "client: the server's garage list reaches the page")
  check(shown().join == true, 'client: a spectator is offered Join')
  car.sent = {}
  RM.lobbyJoin()
  local s = sent('RM_SetSpectating')
  check(s and s.spectating == false, 'client: Join puts them in the field')
  core_vehicles = { replaceVehicle = function () end, spawnNewVehicle = function () end }
  local entered = 0
  be.enterVehicle = function () entered = entered + 1 end
  RM.lobbyTake(1)
  check(sent('RM_TakeGarageCar') and sent('RM_TakeGarageCar').index == 1, 'client: Take asks the server for the car')
  check(entered == 1, 'client: back in their own car first, so it is the one replaced')
  state({ status = 'waiting', noCar = nil }, { phase = 'grid', youSpectating = false })
  frames(1)
  check(at == 'phoenixLobby', "client: somebody else's grid leaves it open")
  state({ status = 'called', gridPos = 1 }, { phase = 'grid' })
  frames(1)
  check(at == 'play', 'client: called to the grid, it closes')
end

print(string.format('lobby_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
