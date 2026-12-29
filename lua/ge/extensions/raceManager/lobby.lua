-- PhoenixRM: THE LOBBY, client side. A full-screen page over the map with everyone
-- on the server, opened once per join. The page is ui/ui-vue/mods/PhoenixRM: its
-- index.js registers it with the game's UI router (BeamNG 0.39), and this opens it
-- and builds all it shows.
--
-- A PAGE THAT DOES NOT COME COSTS NOTHING. It arrives in a mod mounted during the
-- join, so it may be late, refused or not known to an older game. Each of those
-- ends in giveUp: the driver is on the track, with the welcome splash as before.

local D = {}

-- index.js registers the page under this name.
D.ROUTE = 'phoenixLobby'
-- The game's own route for driving. Opened from nowhere else, so never over a
-- loading screen, the pause menu or the vehicle selector.
local HOME = 'play'

local POLL   = 0.5   -- seconds between looks at the router
local STEADY = 4     -- looks in a row on the track before it opens
local WAIT   = 20    -- seconds after the join it may still open by itself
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

function D.lobbyDoc(data)
  data = type(data) == 'table' and data or {}
  local list = {}
  for _, d in ipairs(type(data.drivers) == 'table' and data.drivers or {}) do
    -- `away` has left the server and is only still in the results.
    if type(d) == 'table' and not d.away then
      local name = type(d.alias) == 'string' and d.alias ~= '' and d.alias or tostring(d.name or '?')
      list[#list + 1] = {
        id = d.id, name = name, number = d.number, tag = tagOf(d),
        me = data.myPid ~= nil and tonumber(d.id) == tonumber(data.myPid) or nil,
      }
    end
  end
  return {
    phase = host.derbyOn() and 'Demo derby' or PHASES[data.phase] or 'Waiting',
    track = type(data.layoutName) == 'string' and data.layoutName or '',
    count = #list, players = list,
  }
end

local function push() guihooks.trigger('RaceManagerLobby', D.lobbyDoc(st.data)) end

function D.lobbyState(data)
  st.data = data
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

function D.lobbyUpdate(dt)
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
  st.stage, st.why = 'open', nil
  log('I', 'raceManager', 'Lobby open')
  push()
end

function D.lobbyGone()
  if st.stage == 'open' then st.stage = nil end
  welcome()
end

-- The page's button.
function D.lobbyClose() go(HOME) end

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
