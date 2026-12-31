-- The lobby's "Choose a car": the game's vehicle selector, showing what the Garage List
-- allows, and the way back (raceManager/lobbycars.lua, lobby.lua).
-- Run: lua tests/lobby_cars_test.lua

local check, done = dofile('tests/lib/check.lua')('lobby_cars_test')

-- ---------------------------------------------------------------------------
-- Stubs: the game's router, its selector, and its cars
-- ---------------------------------------------------------------------------
local at, went, hooks, said, swapped, inSession, welcomes
log = function () end
guihooks = { trigger = function (e, p) hooks[#hooks + 1] = { event = e, payload = p } end }
local uiRouter = {
  getCurrent = function () return at and { request = { name = at } } or nil end,
  navigate = function (name) went[#went + 1] = name; at = name; return { success = true } end,
}
local CARS = {
  covet = { model = { paints = { Red = { id = 'red' } } },
    configs = { base = { infoFilename = 'i' }, Rally = { infoFilename = 'i' }, mine = {} } },
  pickup = { model = {}, configs = { d15 = { infoFilename = 'i' } } },
}
core_vehicles = {
  replaceVehicle = function () end,
  getModel = function (m) return CARS[m] or {} end,
  getConfig = function (m, c) return CARS[m] and CARS[m].configs[c] end,
}
local sel
local function selector()
  sel = { search = '', recent = {} }
  -- The game's own filter: a saved car with no info file is hidden.
  function sel.passesFilters(item)
    local c = core_vehicles.getConfig(item.model, item.config)
    return c ~= nil and c.infoFilename ~= nil and (sel.search == '' or item.config:find(sel.search, 1, true) ~= nil)
  end
  sel.own = sel.passesFilters
  function sel.getSearchText() return sel.search end
  function sel.trackRecentVehicle(m, c) sel.recent[#sel.recent + 1] = m .. '/' .. tostring(c) end
  function sel.openVehicleSelectorForChallenge(callback, route, options)
    sel.callback, sel.options = callback, options
    uiRouter.navigate(route)
  end
end
local function shows(model, config) return sel.passesFilters({ model = model, config = config }) end

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local L = dofile('lua/ge/extensions/raceManager/lobby.lua')
L.init({
  welcome = function () welcomes = welcomes + 1 end,
  inSession = function () return inSession end,
  derbyOn = function () return false end,
  isAdmin = function () return false end,
  command = function () end,
  say = function (text) said = text end,
  swapCar = function (model, opts) swapped[#swapped + 1] = { model = model, opts = opts } end,
})

local function run(seconds) for _ = 1, seconds * 10 do L.lobbyUpdate(0.1) end end
local seq = 0
local function lobby(garage, mode, enforce)
  at, went, hooks, said, swapped, inSession, welcomes = 'play', {}, {}, nil, {}, false, 0
  selector()
  extensions = { ui_router = uiRouter, ui_vehicleSelector_general = sel,
    ui_router_routeManager = { getRoute = function (n) return n == 'phoenixLobby' and {} or nil end } }
  L.lobbyReset()
  L.lobbyOffer()
  run(4)
  L.lobbyReady()
  seq = seq + 1
  L.lobbyGarage({ boot = 1, seq = seq, garage = garage or {}, garageMode = mode or 'parts', garageEnforce = enforce == true })
end
local function doc()
  for i = #hooks, 1, -1 do if hooks[i].event == 'RaceManagerLobby' then return hooks[i].payload end end
end
local function note()
  for i = #hooks, 1, -1 do if hooks[i].event == 'RaceManagerLobbyNote' then return hooks[i].payload.msg end end
end
-- As the game does it: the lobby's page goes once the selector is up.
local function choose()
  L.lobbyChoose()
  if at == 'menu.vehiclesnew' then L.lobbyGone() end
end

local LIST = {
  { model = 'covet', label = 'Covet Rally', config = 'rally', spawn = true },
  { model = 'covet', label = 'Mine', config = 'mine', spawn = true },
  { model = 'pickup', label = 'Built in a session', spawn = true },
}

-- ---------------------------------------------------------------------------
-- What is offered, and what shows
-- ---------------------------------------------------------------------------
lobby(LIST, 'parts', false)
check(doc().choose == 'any' and #doc().cars == 3, 'not enforced: any car, and the list beside it')
choose()
check(at == 'menu.vehiclesnew', "Choose opens the game's selector")
check(shows('covet', 'base') and shows('pickup', 'd15'), 'not enforced: everything shows')
check(sel.passesFilters == sel.own, "and the game's filter is not touched")
check(not sel.options.unrestricted, 'props and trailers are left out, as the game does')

lobby(LIST, 'parts', true)
check(doc().choose == 'list', 'enforced: only the list')
choose()
check(shows('covet', 'Rally'), 'a car on the list shows, whatever the case of its name')
check(not shows('covet', 'base') and not shows('pickup', 'd15'), 'one that is not does not, nor another build of a listed model')
check(shows('covet', 'mine'), 'an approved car with no info file shows, which the game would hide')
sel.search = 'rall'
check(not shows('covet', 'mine'), 'but not in a search for another')
check(sel.options.unrestricted, "the player's old filters are cleared, or they could hide the list")

lobby(LIST, 'model', true)
choose()
check(shows('covet', 'base') and shows('pickup', 'd15'), 'Model: any build of a listed model')
lobby({ LIST[1] }, 'model', true)
choose()
check(not shows('pickup', 'd15'), 'Model: not another model')

lobby({ LIST[3] }, 'parts', true)
check(doc().choose == nil and #doc().cars == 1, 'no saved car on the list: Take only')
lobby({}, 'parts', true)
check(doc().choose == 'any', 'an empty list enforces nothing, as on the server')
lobby({ { model = 'modcar', label = 'Mod car', config = 'x', spawn = true } }, 'strict', true)
choose()
check(at == 'phoenixLobby' and (note() or ''):find('Take one from the list', 1, true), 'none of them on this PC: said, and it stays')
check(sel.passesFilters == sel.own, 'with the filter left alone')

-- ---------------------------------------------------------------------------
-- There and back
-- ---------------------------------------------------------------------------
lobby(LIST, 'parts', true)
choose()
check(welcomes == 0, 'the splash waits')
sel.callback('covet', 'Rally', { paint = 'Red' })
check(#swapped == 1 and swapped[1].model == 'covet' and swapped[1].opts.config == 'Rally', 'picking a car swaps to it')
check(swapped[1].opts.paint and swapped[1].opts.paint.id == 'red', 'in the paint picked')
check(at == 'phoenixLobby', 'and the lobby is back at once')
check(sel.passesFilters == sel.own, "the game's own filter is back")
L.lobbyChosen()
L.lobbyReady()
local n = #went
run(3)
check(#went == n and L.lobbyStatus().stage == 'open', 'the closed hook that follows does not open it twice')

lobby(LIST, 'parts', true)
choose()
sel.callback('pickup', 'd15')
check(#swapped == 0 and (said or ''):find('Garage List', 1, true), 'a car off the list that got through is refused')

lobby(LIST, 'parts', true)
choose()
run(1)
at = 'menu'
L.lobbyChosen()
run(1)
check(at == 'phoenixLobby' and #swapped == 0, 'backing out returns to the lobby, with no swap')
check(sel.passesFilters == sel.own, 'and gives the filter back')

lobby(LIST, 'parts', true)
choose()
run(1)
at = 'play'
run(1)
check(at == 'phoenixLobby', 'so does ending on the track with no word from the hook')

lobby(LIST, 'parts', true)
choose()
run(1)
inSession = true
run(1)
check(at == 'play' and L.lobbyStatus().stage == 'closed', 'called to a grid meanwhile: to the track')
check(sel.passesFilters == sel.own and welcomes == 1, 'with the filter back')
L.lobbyChosen()
run(3)
check(at == 'play', 'and it stays there')

lobby(LIST, 'parts', true)
choose()
L.lobbyReset()
check(sel.passesFilters == sel.own, 'leaving the server gives the filter back')

lobby(LIST, 'parts', false)
inSession = true
L.lobbyChoose()
check(at == 'phoenixLobby', 'not from inside a session')
inSession = false
extensions.ui_vehicleSelector_general = nil
L.lobbyChoose()
check(at == 'phoenixLobby' and note(), 'a game without this selector: said, and it stays')
L.lobbyChosen()
run(2)
check(L.lobbyStatus().stage == 'open', "the player's own use of the selector changes nothing here")

-- ---------------------------------------------------------------------------
-- The server names the saved configuration
-- ---------------------------------------------------------------------------
do
  local src = io.open('server/RaceManager/garage.lua'):read('a')
  local pattern = src:match("e%.pc:match%('(.-)'%)")
  check(pattern ~= nil, 'the server sends it')
  check(('vehicles/racetruck/arena.pc'):match(pattern) == 'arena', 'from the path')
  check(('/vehicles/covet/sub/x.pc'):match(pattern) == 'sub/x', 'with its folder, as the game names it')
  check(('settings/default.pc'):match(pattern) == nil, "and none for the player's own default")
end

done()
