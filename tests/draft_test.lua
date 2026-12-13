-- Headless test for the drafting switch (lua/ge/extensions/raceManager/draft.lua,
-- driven from raceManager.lua by the RM_Update broadcast).
--
-- BeamNG's drafting is the GE extension core_interAero, which pushes a wind to
-- every car each frame. Off means: unloaded, the wind it left zeroed on every
-- car, unloaded again after a level load puts it back, and loaded again when
-- the switch comes on or the driver leaves the server. Never read as
-- extensions.core_interAero: that loads it.
--
-- Run from the repo root: lua tests/draft_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- ---------------------------------------------------------------------------
-- BeamNG / BeamMP stubs, plus the extension manager and two cars' wind
-- ---------------------------------------------------------------------------
local handlers, sent = {}, {}

local function makeVehicle(id)
  local v = { id = id, wind = { 1, 2, 3 } }
  function v:getID() return self.id end
  function v:getPosition() return { x = 0, y = 0, z = 0 } end
  function v:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
  function v:getDirectionVector() return { x = 0, y = 1, z = 0 } end
  function v:getVelocity() return { x = 0, y = 0, z = 0 } end
  function v:getJBeamFilename() return 'etk800' end
  function v:queueLuaCommand() end
  function v:setMeshAlpha() end
  function v:setWindAero(x, y, z) self.wind = { x, y, z } end
  return v
end
local own, rival = makeVehicle(7), makeVehicle(42)

be               = { getPlayerVehicle = function () return own end }
getPlayerVehicle = function () return own end
getAllVehicles   = function () return { own, rival } end
getObjectByID    = function (id) return (id == 7 and own) or (id == 42 and rival) or nil end
beamng_version   = '0.39.4.0'
vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log  = function () end
guihooks = { trigger = function () end }

MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
MPVehicleGE        = { isOwn = function (id) return id == 7 end, getVehicles = function () return {} end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler    = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt   = { getConfig = function () return { parts = {}, vars = {} } end }

-- The game's extension manager: loaded names, and every name READ off it, since
-- the real one loads whatever is read.
local loadedExt = { core_interAero = true }
local loads, unloads, reads = 0, 0, {}
local api = {
  isExtensionLoaded = function (name) return loadedExt[name] == true end,
  load   = function (name) loadedExt[name] = true; loads = loads + 1 end,
  unload = function (name) loadedExt[name] = nil; unloads = unloads + 1 end,
}
extensions = setmetatable({}, { __index = function (_, k)
  if api[k] then return api[k] end
  reads[#reads + 1] = k
  if k == 'core_interAero' then loadedExt[k] = true end
  return nil
end })

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

local function serverState(t)
  t.rmProtocol = 2
  t.phase = t.phase or 'waiting'
  t.maxResets = t.maxResets or -1
  t.totalLaps = t.totalLaps or 3
  t.drivers = t.drivers or {}
  handlers['RM_Update'](t)
end
local function frames(n)
  for _ = 1, n or 1 do RM.onUpdate(0.1) end
end
local function calm(v) return v.wind[1] == 0 and v.wind[2] == 0 and v.wind[3] == 0 end
local function lastSent(event)
  for i = #sent, 1, -1 do if sent[i].event == event then return sent[i].payload end end
end

check(type(handlers['RM_Update']) == 'function', 'RM_Update is wired to a handler')

-- ---------------------------------------------------------------------------
-- 1. On, and a server that never mentions it, leave the game alone
-- ---------------------------------------------------------------------------
serverState({})
frames(3)
check(loadedExt.core_interAero == true and unloads == 0 and loads == 0,
  'a broadcast with no drafting field leaves the game\'s drafting as it is')
serverState({ drafting = true })
frames(3)
check(unloads == 0 and loads == 0, 'and so does drafting on')
check(not calm(own) and not calm(rival), 'no car\'s wind is touched')

-- ---------------------------------------------------------------------------
-- 2. Off: unloaded, and every car's wind zeroed
-- ---------------------------------------------------------------------------
serverState({ drafting = false })
check(loadedExt.core_interAero == nil and unloads == 1, 'drafting off unloads core_interAero')
check(calm(own) and calm(rival), 'and zeroes the wind it left on every car, not only ours')
frames(5)
check(unloads == 1, 'once: nothing more to do while it stays out')

-- A level load puts it back (lua/ge/main.lua's presetExtensions).
loadedExt.core_interAero = true
own.wind = { 4, 5, 6 }
frames(1)
check(loadedExt.core_interAero == nil and unloads == 2,
  'the game loading it again on a level load is undone the next frame')
check(calm(own), 'and the wind it pushed meanwhile is cleared')

-- Every broadcast repeats the switch; that is not a reason to load it.
serverState({ drafting = false })
frames(2)
check(loadedExt.core_interAero == nil and loads == 0, 'a repeated off keeps it out')

-- ---------------------------------------------------------------------------
-- 3. Back on: loaded again, because we took it out
-- ---------------------------------------------------------------------------
serverState({ drafting = true })
check(loadedExt.core_interAero == true and loads == 1, 'drafting on loads it back')
frames(3)
check(loads == 1, 'once')

-- On, when we never took it out (the game had not loaded it): not ours to add.
loadedExt.core_interAero = nil
serverState({ drafting = true })
frames(2)
check(loadedExt.core_interAero == nil and loads == 1,
  'drafting on never loads it when we were not the ones to take it out')
loadedExt.core_interAero = true

-- ---------------------------------------------------------------------------
-- 4. The league's rule stays behind: leaving the server, unloading the mod
-- ---------------------------------------------------------------------------
serverState({ drafting = false })
check(loadedExt.core_interAero == nil, 'off again')
RM.onBeamMPServerLeave()
check(loadedExt.core_interAero == true, 'leaving the server puts the game\'s drafting back')
frames(2)
check(loadedExt.core_interAero == true, 'and it stays: the switch went with the server')

serverState({ drafting = false })
check(loadedExt.core_interAero == nil, 'off on a new server')
RM.onExtensionUnloaded()
check(loadedExt.core_interAero == true, 'unloading the mod puts it back too')

-- ---------------------------------------------------------------------------
-- 5. Never read through the extensions table, which would load it
-- ---------------------------------------------------------------------------
local readIt = false
for _, k in ipairs(reads) do if k == 'core_interAero' then readIt = true end end
check(not readIt, 'core_interAero is asked about with isExtensionLoaded, never read off extensions')

-- ---------------------------------------------------------------------------
-- 6. The admin's switch goes to the server
-- ---------------------------------------------------------------------------
RM.setDrafting(false)
local p = lastSent('RM_SetDrafting')
check(p ~= nil and p.enabled == false, 'setDrafting(false) asks the server for drafting off')
RM.setDrafting(true)
p = lastSent('RM_SetDrafting')
check(p ~= nil and p.enabled == true, 'and setDrafting(true) for on')

print(string.format('draft_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
