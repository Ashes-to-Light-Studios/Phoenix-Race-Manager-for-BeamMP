-- PhoenixRM: THE LOBBY, client side. A full-screen page over the map with everyone
-- on the server, the garage's cars and Join, opened once per join. The page is ui/ui-vue/mods/PhoenixRM: its
-- index.js registers it with the game's UI router (BeamNG 0.39), and this opens it
-- and builds all it shows.
--
-- A PAGE THAT DOES NOT COME COSTS NOTHING. It arrives in a mod mounted during the
-- join, so it may be late, refused or not known to an older game. Each of those
-- ends in giveUp: the driver is on the track, with the welcome splash as before.
--
-- IT GETS OUT OF THE WAY. The page covers the HUD apps, Ready and the lights with
-- them, so it closes itself the moment this driver is called to a grid.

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

local host
local st = {}

local function fresh()
  st = {
    offered = false,   -- this join has had its chance
    stage   = nil,     -- 'wait', 'opening', 'open', or nil
    left    = 0,       -- of the stage
    poll    = 0,
    steady  = 0,
    welcome = false,   -- the splash is still owed for this join
    data    = nil,     -- the last RM_Update
    garage  = nil,     -- the last RM_Garage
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
  st.stage, st.why = nil, why
  log('W', 'raceManager', 'Lobby not opened: ' .. why)
  welcome()
end

local function open()
  -- Before the page loads: a grid called while it does still closes it.
  st.busy = host.inSession()
  local ok, why = go(D.ROUTE)
  if not ok then return giveUp(why) end
  st.stage, st.left = 'opening', MOUNT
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

function D.lobbyDoc(data)
  data = type(data) == 'table' and data or {}
  local list, mine = {}, rowOf(data)
  for _, d in ipairs(type(data.drivers) == 'table' and data.drivers or {}) do
    -- `away` has left the server and is only still in the results.
    if type(d) == 'table' and not d.away then
      local name = type(d.alias) == 'string' and d.alias ~= '' and d.alias or tostring(d.name or '?')
      list[#list + 1] = {
        id = d.id, name = name, number = d.number, tag = tagOf(d),
        me = d == mine or nil,
      }
    end
  end
  local cars = carsOf(st.garage)
  local text, join = youOf(data, mine, #cars > 0)
  return {
    phase = host.derbyOn() and 'Demo derby' or PHASES[data.phase] or 'Waiting',
    track = type(data.layoutName) == 'string' and data.layoutName or '',
    count = #list, players = list,
    -- Only these are let on the server, or they are only offered.
    cars = cars, locked = type(st.garage) == 'table' and st.garage.garageEnforce == true or nil,
    you = text, join = join ~= nil or nil, canTake = not host.inSession() or nil,
  }
end

local function push()
  st.derby = host.derbyOn()
  guihooks.trigger('RaceManagerLobby', D.lobbyDoc(st.data))
end

function D.lobbyState(data)
  st.data = data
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
  st.stage, st.left, st.poll, st.steady = 'wait', WAIT, 0, 0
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
  if host.derbyOn() ~= st.derby then push() end
end

function D.lobbyUpdate(dt)
  if st.stage == 'open' then return watch(dt) end
  if st.stage ~= 'wait' and st.stage ~= 'opening' then return end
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
  if st.steady >= STEADY then return open() end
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
  if st.stage == 'open' then st.stage = nil end
  welcome()
end

-- The page's buttons.
function D.lobbyClose() go(HOME) end

-- Asked again here, not taken from the page: it may be a push behind.
function D.lobbyJoin()
  local data = type(st.data) == 'table' and st.data or {}
  local _, join = youOf(data, rowOf(data), false)
  if join == 'grid' then host.joinGrid() elseif join then host.joinField() end
end

function D.lobbyTake(index)
  if not host.inSession() then host.takeCar(index) end
end

-- Leaving a server: the next join gets its own.
function D.lobbyReset() fresh() end

-- Console: raceManager.lobbyShow() opens it at any time, and
-- dump(raceManager.lobbyStatus()) says why it did not open by itself.
function D.lobbyShow() open() end

function D.lobbyStatus()
  return { stage = st.stage or 'closed', offered = st.offered, registered = registered(),
    route = where(), why = st.why }
end

function D.init(h) host = h end

return D
