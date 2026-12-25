-- The client extension on a two-gate circuit, with one car to drive round it.
--
--   local car = dofile('tests/lib/client.lua')
--   car.startRace(5)
--   car.moveTo(95); car.moveTo(105)   -- over gate 1
--   car.hooks                          -- what the UI was sent; car.hooks = {} clears it
--   car.sent, car.handlers, car.veh, car.RM

-- ---------------------------------------------------------------------------
-- BeamNG / BeamMP stubs
-- ---------------------------------------------------------------------------
local C = { sent = {}, hooks = {}, handlers = {} }
local handlers = C.handlers

local veh = { id = 7, x = 0, y = 0, z = 0, hx = 0, hy = 1 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = self.hx, y = self.hy, z = 0 } end
function veh:getVelocity() return { x = 0, y = 0, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z) self.x, self.y, self.z = x, y, z end
function veh:queueLuaCommand() end
function veh:setMeshAlpha() end

be               = { getPlayerVehicle = function () return veh end }
getPlayerVehicle = function (_) return veh end
getAllVehicles   = function () return { veh } end
beamng_version   = '0.39.0.0'

vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log  = function () end
guihooks = { trigger = function (e, p) C.hooks[#C.hooks + 1] = { event = e, payload = p } end }
-- debugDrawer is deliberately NOT stubbed. The draw path checks for it and
-- returns when it is absent, so leaving it nil keeps every frame here on the
-- logic under test instead of building gate geometry this file never looks at.
-- Stubbing it only half way is worse than not at all: the draw runs and then
-- reaches for ColorF, which is not here either.

MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function (e, p) C.sent[#C.sent + 1] = { event = e, payload = p } end
AddEventHandler    = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt   = { getConfig = function ()
  return { parts = {}, vars = {}, configName = 'Stock' }
end }

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

-- ---------------------------------------------------------------------------
-- Harness helpers
-- ---------------------------------------------------------------------------
local function serverState(t) t.rmProtocol = 2; handlers['RM_Update'](t) end
local function frame(n)
  for _ = 1, (n or 1) do RM.onUpdate(0.05) end
end

-- Put the car somewhere and let a frame observe it there. Crossing detection
-- works on the SEGMENT between two frames, so a gate is cleared by being on
-- either side of it on consecutive frames -- teleporting past one in a single
-- step clears nothing, which is the same rule a real car obeys.
local function moveTo(y, x)
  veh.x, veh.y, veh.z = x or 0, y, 0
  frame()
end

-- A two-gate circuit. The LAST checkpoint is the start/finish line, so gate 2
-- at y=200 is the line and gate 1 at y=100 is the rest of the lap.
local SF_Y = 200
local function loadCircuit()
  handlers['RM_ApplyLayout']({
    name = 'oval', width = 40, height = 10, depth = 2,
    checkpoints = {
      { x = 0, y = 100,  z = 0, hx = 0, hy = 1 },
      { x = 0, y = SF_Y, z = 0, hx = 0, hy = 1 },
    },
  })
end

local function startRace(laps)
  -- RELEASE THE SPECTATOR LOCK FIRST. Nothing else clears it: resetLapTracking
  -- does not, because in a real session the SERVER releases it when the session
  -- ends. A block that finished a driver therefore leaves the lock standing,
  -- and every approach check after it returns early on spectatorLock -- so the
  -- next block's flags silently never fire and the failure looks like the
  -- watcher being broken rather than the harness not ending the last race.
  handlers['RM_ReleaseSpectate']({ source = 'race' })
  loadCircuit()
  serverState({ phase = 'racing', totalLaps = laps, maxResets = -1, drivers = {} })
  moveTo(10)
end

C.veh, C.RM, C.SF_Y = veh, RM, SF_Y
C.serverState, C.frame, C.moveTo = serverState, frame, moveTo
C.loadCircuit, C.startRace = loadCircuit, startRace
return C
