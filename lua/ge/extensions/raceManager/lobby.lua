-- PhoenixRM: THE LOBBY, client side. A full-screen page over the map with everyone on
-- the server, the rules, the last results, the garage's cars, Join, and an admin's
-- start buttons. It opens once per join, again when an event is over, and by a button
-- or a key (settings/inputmaps/keyboard_phoenixRM.json). The page is
-- ui/ui-vue/mods/PhoenixRM: its index.js registers it with the game's UI router
-- (BeamNG 0.39), and this opens it and builds all it shows (the wording of the rules
-- and results is lobbyinfo.lua, an admin's Race setup lobbysetup.lua, and the game's
-- vehicle selector lobbycars.lua).
--
-- A PAGE THAT DOES NOT COME COSTS NOTHING. It arrives in a mod mounted during the
-- join, so it may be late, refused or not known to an older game. Each of those
-- ends in giveUp: the driver is on the track, with the welcome splash as before.
--
-- IT GETS OUT OF THE WAY. The page covers the HUD apps, Ready and the lights with
-- them, so it closes itself the moment this driver is called to a grid.

local info = require('raceManager/lobbyinfo')
local setup = require('raceManager/lobbysetup')
local cars = require('raceManager/lobbycars')

local D = {}

-- index.js registers the page under this name.
D.ROUTE = 'phoenixLobby'
-- The game's own route for driving. Opened from nowhere else, so never over a
-- loading screen, the pause menu or the vehicle selector.
local HOME = 'play'

local POLL   = 0.5   -- seconds between looks at the router
local STEADY = 4     -- looks in a row on the track before it opens
-- Seconds after the join it may still open by itself. A first join, with the map
-- still streaming in, took 13 on one PC.
local WAIT   = 40
local MOUNT  = 5     -- seconds the page has to report in once opened
local AFTER  = 5     -- seconds from the end of an event to the lobby, to see the finish

local host
local st = {}

local function fresh()
  st = {
    offered = false,   -- this join has had its chance
    stage   = nil,     -- 'wait', 'opening', 'open', 'away' (choosing a car), or nil
    hold    = 0,       -- seconds before 'wait' starts looking
    back    = false,   -- this 'wait' is for the return after an event
    left    = 0,       -- of the stage
    poll    = 0,
    steady  = 0,
    seen    = false,   -- 'away': the vehicle selector did come up
    shut    = false,   -- and is closed again
    welcome = false,   -- the splash is still owed for this join
    data    = nil,     -- the last RM_Update
    garage  = nil,     -- the last RM_Garage
    arena   = nil,     -- the last RM_DerbyUpdate
    live    = false,   -- an event was on at the last look
    result  = nil,     -- the last event's results, kept when the server clears them
    of      = nil,     -- and what it was: 'race' or 'derby'
    news    = false,   -- just in: the page turns to them by itself
    admin   = false,   -- what the page was last told
    busy    = false,   -- in a session at the last look
    derby   = false,   -- what the page was last told
    why     = nil,     -- why it last did not open, for lobbyStatus
  }
end
fresh()

local function router()
  local r = extensions and extensions.ui_router
  return type(r) == 'table' and r.navigate and r.getCurrent and r or nil
end

-- In the router means drawn too: index.js tells the page's side first.
local function registered()
  local m = extensions and extensions.ui_router_routeManager
  if type(m) ~= 'table' or not m.getRoute then return false end
  local ok, route = pcall(m.getRoute, D.ROUTE)
  return ok and route ~= nil
end

local function where()
  local r = router()
  local ok, e = pcall(function () return r.getCurrent() end)
  return ok and type(e) == 'table' and type(e.request) == 'table' and e.request.name or nil
end

local function go(name)
  local r = router()
  if not r then return false, 'no UI router in this game' end
  local ok, res = pcall(r.navigate, name)
  if not ok then return false, tostring(res) end
  if type(res) == 'table' and res.success == false then return false, tostring(res.reason) end
  return true
end

local function welcome()
  if not st.welcome then return end
  st.welcome = false
  host.welcome()
end

local function giveUp(why)
  -- After an event it is no fault: the driver may well be in a menu.
  log(st.back and 'I' or 'W', 'raceManager', 'Lobby not opened: ' .. why)
  st.stage, st.why, st.back = nil, why, false
  welcome()
end

local function open()
  -- Before the page loads: a grid called while it does still closes it.
  st.busy = host.inSession()
  local ok, why = go(D.ROUTE)
  if not ok then return giveUp(why) end
  st.stage, st.left, st.back = 'opening', MOUNT, false
end

-- ---------------------------------------------------------------------------
-- What the page shows
-- ---------------------------------------------------------------------------
-- The panel's own words for them (panel/derbydrag.js).
local PHASES = {
  waiting = 'Waiting', qualifying = 'Qualifying', grid = 'Grid Locked',
  countdown = 'Countdown', racing = 'Racing', finished = 'Race Over',
}
local STATUS = {
  racing = 'RACING', qualifying = 'QUALIFYING', gridded = 'READY', called = 'NOT READY',
  finished = 'FINISHED', dnf = 'OUT', dsq = 'DSQ',
}

local function tagOf(d)
  if STATUS[d.status] then return STATUS[d.status] end
  if d.noCar and not d.adminEntry then return 'NO CAR' end
  return d.spectating and 'WATCHING' or 'IN CAR'
end

local function rowOf(data)
  if data.myPid == nil then return nil end
  for _, d in ipairs(type(data.drivers) == 'table' and data.drivers or {}) do
    if type(d) == 'table' and tonumber(d.id) == tonumber(data.myPid) then return d end
  end
end

-- By INDEX, as Take sends it: a row with no stored car is left out, never renumbered.
local function carsOf(g)
  local list = {}
  for i, e in ipairs(type(g) == 'table' and type(g.garage) == 'table' and g.garage or {}) do
    if type(e) == 'table' and e.spawn then
      list[#list + 1] = { index = i, label = tostring(e.label or e.model or '?'),
        class = type(e.class) == 'string' and e.class ~= '' and e.class or nil }
    end
  end
  return list
end

-- The phases the server refuses Join in, unless an event loop is on.
local UNDERWAY = { countdown = true, racing = true, qualifying = true }

-- Where this driver stands, and what Join would do: 'field', 'grid' (it formed
-- without them), or nil for no button.
local function youOf(data, me, cars)
  if not me then return '', nil end
  local loop = type(data.loop) == 'table' and data.loop.name
  if me.spectating then
    if loop then return 'Join "' .. tostring(loop) .. '" whenever you like.', 'field' end
    if UNDERWAY[data.phase] then return 'A session is running. You can join when it ends.', nil end
    return 'You are watching. Join to race.', 'field'
  end
  if host.inSession() then return 'You are in this session.', nil end
  if data.myJoinable then return 'The grid formed without you. Join to start from the back.', 'grid' end
  if me.noCar and not me.adminEntry then
    return cars and 'Take a car to get a place on the grid.'
      or 'Spawn a car on the track to get a place on the grid.', nil
  end
  return 'You are in the next session.', nil
end

-- ---------------------------------------------------------------------------
-- An admin's start buttons
-- ---------------------------------------------------------------------------
-- A button's id, which is all the page sends back, and the panel's own command for it.
-- The server checks every one of them again.
local COMMANDS = {
  quali = 'startQualifying', race = 'generateGrid', derby = 'derbyFormUp',
  go = 'startCountdown', pace = 'startRace', all = 'readyAll', off = 'endRace',
  derbyGo = 'derbyStart', derbyAll = 'derbyReadyAll', derbyOff = 'derbyEnd',
}
-- These let the field go: the lobby closes, to watch.
local GO = { go = true, pace = true, derbyGo = true }

-- The field is called: who is ready, and the buttons that come next.
local function called(ready, waiting, go, label, all, off)
  local total = ready + #waiting
  local ask = ready > 0 and #waiting > 0 and 'Start without '
    .. (#waiting == 1 and waiting[1] or #waiting .. ' drivers') .. '?' or nil
  local buttons = { { id = go, label = label, off = ready == 0 or nil, ask = ask } }
  if #waiting > 0 then buttons[2] = { id = all, label = 'Ready All', minor = true } end
  buttons[#buttons + 1] = { id = off, label = 'Call it off', minor = true }
  return { text = 'Ready ' .. ready .. '/' .. total, buttons = buttons }
end

-- nil for anyone but an admin or moderator, and while an event runs.
local function startOf(data)
  if not host.isAdmin() then return nil end
  local ready, waiting = 0, {}
  if host.derbyOn() then
    local d = type(st.arena) == 'table' and st.arena or {}
    if d.derbyPhase ~= 'forming' then return nil end
    for _, p in ipairs(type(d.players) == 'table' and d.players or {}) do
      if p.ready == false then waiting[#waiting + 1] = info.nameOf(p) else ready = ready + 1 end
    end
    return called(ready, waiting, 'derbyGo', 'Start Derby', 'derbyAll', 'derbyOff')
  end
  if data.phase == 'grid' then
    for _, d in ipairs(type(data.drivers) == 'table' and data.drivers or {}) do
      if d.status == 'called' then waiting[#waiting + 1] = info.nameOf(d)
      elseif d.status == 'gridded' then ready = ready + 1 end
    end
    -- The server refuses whichever of the two this session is not set up for.
    local pace = data.paceLap and not data.pointToPoint and data.sessionKind ~= 'quali'
    return called(ready, waiting, pace and 'pace' or 'go', pace and 'Start Race' or 'Start Countdown', 'all', 'off')
  end
  if data.phase ~= 'waiting' and data.phase ~= 'finished' then return nil end
  local arena = info.hasArena(st.arena)
  return {
    text = arena and 'Start an event' or 'Start an event (no derby arena is loaded)',
    buttons = { { id = 'quali', label = 'Qualifying' }, { id = 'race', label = 'Race' },
      { id = 'derby', label = 'Derby', off = not arena or nil } },
  }
end

-- `id` from the page. Looked up again: the page may be a push behind.
function D.lobbyStart(id)
  local start = startOf(type(st.data) == 'table' and st.data or {})
  for _, b in ipairs(start and start.buttons or {}) do
    if b.id == id and not b.off then
      host.command(COMMANDS[id])
      if GO[id] then D.lobbyClose() end
      return
    end
  end
end

function D.lobbyDoc(data)
  data = type(data) == 'table' and data or {}
  local list, mine = {}, rowOf(data)
  for _, d in ipairs(type(data.drivers) == 'table' and data.drivers or {}) do
    -- `away` has left the server and is only still in the results.
    if type(d) == 'table' and not d.away then
      list[#list + 1] = {
        id = d.id, name = info.nameOf(d), number = d.number, tag = tagOf(d),
        me = d == mine or nil, bot = d.bot or nil,
      }
    end
  end
  local takes = carsOf(st.garage)
  local text, join = youOf(data, mine, #takes > 0)
  local watching = host.watching and host.watching()
  local entry = mine and mine.lobbyEntry and not watching and not host.inSession()
  if entry then
    text, join = mine.queued and 'In line for the next race.' or 'Spectating with your selected car.', nil
  end
  if watching and not host.inSession() then
    text, join = 'Choose a vehicle to drive or spectate without a car.', nil
  end
  return {
    phase = host.derbyOn() and 'Demo derby' or PHASES[data.phase] or 'Waiting',
    track = type(data.layoutName) == 'string' and data.layoutName or '',
    count = #list, players = list,
    -- Only these are let on the server, or they are only offered.
    cars = takes, choose = cars.offer(st.garage), locked = type(st.garage) == 'table' and st.garage.garageEnforce == true or nil,
    enterNext = entry and not mine.queued or nil, enterNow = entry and mine.joinNow or nil,
    queued = entry and mine.queued or nil, watching = watching or entry or nil,
    you = text, join = join ~= nil or nil, canTake = not host.inSession() or nil,
    rules = info.raceRules(data), derby = info.derbyRules(type(st.arena) == 'table' and st.arena or {}),
    result = st.result, news = st.news or nil, start = startOf(data),
    setup = host.isAdmin() or nil,
  }
end

local function push()
  st.derby, st.admin = host.derbyOn(), host.isAdmin()
  local data, arena = type(st.data) == 'table' and st.data or {}, type(st.arena) == 'table' and st.arena or {}
  setup.now(data.layoutName, arena.arena, st.derby or (data.phase ~= 'waiting' and data.phase ~= 'finished'),
    UNDERWAY[data.phase] == true, type(data.loop) == 'table' and data.loop.name or nil)
  guihooks.trigger('RaceManagerLobby', D.lobbyDoc(st.data))
end

-- ---------------------------------------------------------------------------
-- After an event
-- ---------------------------------------------------------------------------
local LIVE = { grid = true, countdown = true, racing = true, qualifying = true }

-- Both kinds' results stay on the wire until the next one: after a derby, the race
-- before it is still "finished". So only the kind that ran last is taken.
local function keep(kind, result)
  if not result or (st.of ~= nil and st.of ~= kind) then return false end
  st.result, st.of = result, kind
  return true
end

-- An event over, or called off: back to the lobby, for everyone. Not one that is on
-- again by then (a restart, or the race straight after qualifying).
local function follow(kind)
  local was, data = st.live, type(st.data) == 'table' and st.data or {}
  st.live = LIVE[data.phase] == true or host.derbyOn()
  if st.live then
    st.of, st.news = host.derbyOn() and 'derby' or 'race', false
    if st.back then st.stage, st.back = nil, false end
  end
  local kept = false
  if kind == 'derby' then
    kept = st.arena.derbyPhase == 'finished' and keep(kind, info.derbyResult(st.arena))
  elseif data.phase == 'finished' then
    kept = keep(kind, info.raceResult(data))
  elseif data.phase == 'waiting' and data.sessionKind == 'quali' then
    kept = keep(kind, info.qualiResult(data))
  end
  if not was or st.live then return end
  st.news = kept
  if st.stage == nil and router() then
    st.stage, st.back, st.hold, st.left, st.poll, st.steady = 'wait', true, AFTER, WAIT, 0, 0
  end
end

function D.lobbyState(data)
  st.data = data
  follow('race')
  if st.stage == 'open' then push() end
end

-- From derby.lua, once it has taken the phase in.
function D.lobbyDerby(data)
  st.arena = data
  follow('derby')
  if st.stage == 'open' then push() end
end

-- `seq` drops a list that arrives after a newer one, as the panel does.
function D.lobbyGarage(data)
  local was = st.garage
  if was and data.boot == was.boot and (tonumber(data.seq) or 0) < (tonumber(was.seq) or 0) then return end
  st.garage = data
  if st.stage == 'open' then push() end
end

-- ---------------------------------------------------------------------------
-- Opening and closing
-- ---------------------------------------------------------------------------
-- Every targeted state reply lands here; only the first of a join counts.
function D.lobbyOffer()
  if st.offered then return end
  st.offered, st.welcome = true, true
  if not router() then return giveUp('no UI router in this game') end
  st.stage, st.hold, st.left, st.poll, st.steady = 'wait', 0, WAIT, 0, 0
end

-- Open: called to a grid closes it, on the edge, so one opened by hand during a
-- session stays. The derby's phase comes on its own event, hence the look at it.
local function watch(dt)
  st.poll = st.poll - dt
  if st.poll > 0 then return end
  st.poll = POLL
  local was = st.busy
  st.busy = host.inSession()
  if st.busy and not was then return D.lobbyClose() end
  if host.derbyOn() ~= st.derby or host.isAdmin() ~= st.admin then push() end
end

-- Away choosing a car: back once the game's selector is closed, whichever way. Called to a
-- grid meanwhile, to the track, as the lobby itself would be.
local function watchAway(dt)
  st.poll, st.left = st.poll - dt, st.left - dt
  if st.poll > 0 then return end
  st.poll = POLL
  if host.inSession() then
    st.stage = nil
    cars.close()
    D.lobbyClose()
    return welcome()
  end
  local at = where()
  if at == cars.ROUTE then st.seen = true
  -- The hook that says so did not come, or the selector never did.
  elseif at == HOME and (st.seen or st.left <= 0) then st.shut = true end
  if not st.shut then return end
  cars.close()
  open()
end

function D.lobbyUpdate(dt)
  if st.stage == 'open' then return watch(dt) end
  if st.stage == 'away' then return watchAway(dt) end
  if st.stage ~= 'wait' and st.stage ~= 'opening' then return end
  if st.stage == 'wait' and st.hold > 0 then
    st.hold = st.hold - dt
    return
  end
  st.left = st.left - dt
  if st.stage == 'opening' then
    if st.left > 0 then return end
    -- Never leave a driver on a blank page.
    if where() == D.ROUTE then go(HOME) end
    return giveUp('the page did not load')
  end
  st.poll = st.poll - dt
  if st.poll > 0 then return end
  st.poll = POLL
  -- Back after a dropped connection, and put back in the race.
  if host.inSession() then return giveUp('this driver is in a session') end
  local known, at = registered(), where()
  st.steady = known and at == HOME and st.steady + 1 or 0
  if st.steady >= STEADY or (st.steady > 0 and host.watching and host.watching()) then return open() end
  if st.left <= 0 then
    giveUp(known and 'the game was on "' .. tostring(at) .. '", not on the track'
      or 'the page is not registered with the game')
  end
end

-- The page, as it mounts and as it goes.
function D.lobbyReady()
  st.stage, st.why, st.poll = 'open', nil, 0
  log('I', 'raceManager', 'Lobby open')
  push()
end

function D.lobbyGone()
  -- For the vehicle selector: it comes back, and the splash waits for that.
  if st.stage == 'away' then return setup.close() end
  if st.stage == 'open' then st.stage, st.news = nil, false end
  setup.close()
  welcome()
end

-- The page's buttons.
function D.lobbyClose() go(HOME) end

-- Asked again here, not taken from the page: it may be a push behind.
function D.lobbySpectate()
  if not host.inSession() and D.lobbyDoc(st.data).watching then
    host.spectate()
    D.lobbyClose()
  end
end

function D.lobbyEntry(action)
  local doc = D.lobbyDoc(st.data or {})
  if (action == 'now' and doc.enterNow) or (action == 'next' and doc.enterNext)
      or (action == 'cancel' and doc.queued) then host.entry(action) end
end

function D.lobbyJoin()
  local data = type(st.data) == 'table' and st.data or {}
  local _, join = youOf(data, rowOf(data), false)
  if join == 'grid' then host.joinGrid() elseif join then host.joinField() end
end

function D.lobbyTake(index)
  if not host.inSession() then host.takeCar(index) end
end

-- The game's vehicle selector. The page goes, and comes back with the car or without.
function D.lobbyChoose()
  if st.stage ~= 'open' or host.inSession() then return end
  st.stage, st.left, st.poll, st.seen, st.shut = 'away', MOUNT, POLL, false, false
  local ok, why = cars.choose(st.garage, function ()
    cars.close()
    if st.stage == 'away' then open() end
  end)
  if ok then return end
  st.stage = 'open'
  guihooks.trigger('RaceManagerLobbyNote', { msg = why })
end

-- The game's hook, for any use of the selector. Looked at a moment later: it comes while
-- the router is still on its way out.
function D.lobbyChosen()
  if st.stage == 'away' then st.shut = true end
end

-- Race setup (lobbysetup.lua): the page's own calls, and the server's lists for it.
function D.lobbySetup(on) if on then setup.open() else setup.close() end end
D.lobbyRule, D.lobbySaved = setup.rule, setup.saved
D.lobbyTrack, D.lobbyArena = setup.track, setup.arena
D.lobbyLayouts, D.lobbyArenas = setup.layouts, setup.derbies

function D.lobbySheet(raw)
  local ok, data = pcall(jsonDecode, raw)
  if ok and type(data) == 'table' then setup.sheet(data) end
end

-- Leaving a server: the next join gets its own.
function D.lobbyReset()
  fresh()
  cars.close()
  setup.reset()
end

-- The Lobby button and the key. Not over a session this driver is in, where it would
-- cover the road, and not over a menu.
function D.lobbyToggle()
  if st.stage == 'open' or st.stage == 'opening' then return D.lobbyClose() end
  if not router() or not registered() then return host.say('This game has no lobby page.') end
  if where() ~= HOME then return end
  if host.inSession() then return host.say('The lobby opens once you are out of this session.') end
  open()
end

-- Console: raceManager.lobbyShow() opens it at any time, and
-- dump(raceManager.lobbyStatus()) says why it did not open by itself.
function D.lobbyShow() open() end

function D.lobbyStatus()
  return { stage = st.stage or 'closed', offered = st.offered, registered = registered(),
    route = where(), why = st.why }
end

function D.init(h)
  host = h
  setup.init(h)
  cars.init(h)
end

return D
