-- Headless test for THE CAUTION SPEED WARNING in lua/ge/extensions/raceManager.lua
-- and raceManager/lights.lua.
--
-- A car held to the caution speed and over it is told to SLOW DOWN: on the
-- HUD line, the panel (RaceManagerUpdate mySlow) and the Lights app. Held
-- means the pace lap, or a caution once the car's own place has locked:
--   * Race back to the line: the leader first, each car at its own crossing.
--     A car still racing back is racing, and is not warned.
--   * Freeze at the call: every car at once.
-- Never under a red (the field is stopped), never with the warning off, never
-- for a car not racing. Shown in the driver's own units, BeamNG's Units option.
--
-- Run from the repo root: lua5.3 tests/caution_speed_client_test.lua
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local notices, handlers, lights = {}, {}, {}
local lastUpdate, hudLine = nil, nil
local veh = { id = 7, x = 0, y = 0, z = 0, speed = 0 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = 0, y = 1, z = 0 } end
function veh:getVelocity() return { x = 0, y = self.speed, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation() end
function veh:queueLuaCommand() end
function veh:setMeshAlpha() end

be               = { getPlayerVehicle = function () return veh end }
getPlayerVehicle = function (_) return veh end
getAllVehicles   = function () return { veh } end
beamng_version   = '0.39.0.0'
vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log  = function () end
-- BeamNG's Units option, as the speedometer reads it.
local units = 'imperial'
settings = { getValue = function (key) if key == 'uiUnitLength' then return units end end }
guihooks = { trigger = function (e, p)
  if e == 'RaceManagerNotice' then notices[#notices + 1] = p end
  if e == 'RaceManagerUpdate' then lastUpdate = p end
  if e == 'RaceManagerLights' then lights[#lights + 1] = p end
  if e == 'Message' then hudLine = p.msg end
end }
MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function () end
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

-- 50 MPH and warned unless a test says otherwise; our row is racing.
local SPEED = { v = 50, unit = 'mph', warn = true }
local function update(t, row)
  t.rmProtocol = 2
  t.phase = t.phase or 'racing'
  if t.cautionSpeed == nil then t.cautionSpeed = SPEED end
  local me = { id = 1, name = 'Me', status = 'racing' }
  for k, v in pairs(row or {}) do me[k] = v end
  t.drivers = t.drivers or { me }
  handlers['RM_Update'](t)
end
local function frames(secs)
  for _ = 1, math.floor(secs / 0.05 + 0.5) do RM.onUpdate(0.05) end
end
local function hud()
  hudLine = nil
  frames(3)
  return hudLine
end
local function light() return lights[#lights] end
local function noticed(msg)
  for _, n in ipairs(notices) do
    if n.msg == msg then return n end
  end
end
local MPH = 0.44704
local LOCKED = { cautionDown = 0 }

update({ flag = 'green' })

-- ---------------------------------------------------------------------------
-- 1. RACE BACK TO THE LINE: racing until our own place locks
-- ---------------------------------------------------------------------------
veh.speed = 80 * MPH
update({ flag = 'yellow', cautionPending = true })
frames(1)
check(lastUpdate.mySlow == nil, 'racing back to the line is racing: no warning at 80 MPH')
update({ flag = 'yellow', caution = true })
frames(1)
update({ flag = 'yellow', caution = true })
check(lastUpdate.mySlow == nil, 'official on the leader\'s crossing, ours not yet: still no warning')
check(lastUpdate.myRacingBack == true, 'and the panel is told we are still racing back')
check(light().light == 'cautionBack', 'and so are the lights')
check(hud():find('race back to the line', 1, true) ~= nil,
  'and the HUD (got ' .. tostring(hudLine) .. ')')

-- Our crossing locks the place: from here we are held to it.
update({ flag = 'yellow', caution = true }, LOCKED)
frames(0.2)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow == nil, 'not on one sample: it must hold half a second')
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
local s = lastUpdate.mySlow
check(s and s.speed == '80 MPH' and s.limit == '50 MPH',
  'locked and over, SLOW DOWN with the speed and the limit (got '
    .. tostring(s and s.speed) .. ' / ' .. tostring(s and s.limit) .. ')')
check(lastUpdate.myRacingBack ~= true, 'and no longer racing back')
check(light().light == 'slow' and light().slow == '50 MPH',
  'the lights say SLOW DOWN, with the limit')
check(hud() == 'SLOW DOWN: the caution speed is 50 MPH (80 KM/H).',
  'the HUD says it in both units, ours first (got ' .. tostring(hudLine) .. ')')

-- Riding the number: on at 2 MPH over, off at the limit itself.
veh.speed = 49 * MPH
frames(0.5)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow == nil, 'at the limit again, the warning goes')
check(light().light == 'caution', 'and the light is the caution again')
veh.speed = 51.5 * MPH
frames(1.5)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow == nil, 'a speedometer\'s worth over is not warned')
veh.speed = 53 * MPH
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow ~= nil, '2 MPH over is')
veh.speed = 50.5 * MPH
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow ~= nil, 'and stays on until back at the limit, so it does not flicker')

-- A RED OUTRANKS IT: the field is stopped.
veh.speed = 80 * MPH
update({ flag = 'red', caution = true }, LOCKED)
frames(1)
update({ flag = 'red', caution = true }, LOCKED)
check(lastUpdate.mySlow == nil, 'never under a red')
check(light().light == 'red', 'the red is the light')
update({ flag = 'yellow', caution = true }, LOCKED)
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow ~= nil, 'the red lifted, it is back')

-- THE GREEN ENDS IT, and is the green flag on the lights.
lights = {}
update({ flag = 'green' })
frames(0.2)
update({ flag = 'green' })
check(lastUpdate.mySlow == nil, 'the green ends it')
check(light() and light().moment == 'green', 'and the lights show the green flag')

-- ---------------------------------------------------------------------------
-- 2. FREEZE AT THE CALL: locked in the same update, warned at once
-- ---------------------------------------------------------------------------
update({ flag = 'yellow', caution = true }, LOCKED)
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow ~= nil, 'frozen at the call, the whole field is held to it')
update({ flag = 'green' })

-- ---------------------------------------------------------------------------
-- 3. IN THE DRIVER'S OWN UNITS
-- ---------------------------------------------------------------------------
units = 'metric'
update({ flag = 'yellow', caution = true }, LOCKED)
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
s = lastUpdate.mySlow
check(s and s.speed == '129 KM/H' and s.limit == '80 KM/H',
  'a metric driver is told in km/h (got ' .. tostring(s and s.speed) .. ' / '
    .. tostring(s and s.limit) .. ')')
check(lastUpdate.mySpeedText == '80 KM/H (50 MPH)', 'their units first')
check(lastUpdate.myUnits == 'kmh', 'and the panel knows their units, for the setting box')
check(hud() == 'SLOW DOWN: the caution speed is 80 KM/H (50 MPH).', 'and the HUD')
update({ flag = 'green' })

-- Set in km/h by a metric admin, an imperial driver sees miles.
units = 'imperial'
SPEED = { v = 100, unit = 'kmh', warn = true }
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySpeedText == '62 MPH (100 KM/H)', 'converted from the unit it was set in')
veh.speed = 60 * MPH
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow == nil, 'and judged on that limit: 60 MPH is under 100 km/h')
SPEED = { v = 50, unit = 'mph', warn = true }
update({ flag = 'green' })

-- The Units option unreadable: the unit it was set in, first.
units = nil
update({ flag = 'green' })
check(lastUpdate.mySpeedText == '50 MPH (80 KM/H)', 'units unknown, the unit it was set in')
check(lastUpdate.myUnits == nil, 'and the panel is not told a unit it does not know')
units = 'imperial'

-- ---------------------------------------------------------------------------
-- 4. THE PACE LAP: everyone, no lock needed
-- ---------------------------------------------------------------------------
veh.speed = 70 * MPH
notices = {}
update({ flag = 'yellow', pacing = true, paceLap = true })
check(noticed('PACE LAP') and noticed('PACE LAP').sub == 'Hold position - 50 MPH (80 KM/H)',
  'the pace lap notice says the setting, not a fixed number')
frames(1)
update({ flag = 'yellow', pacing = true, paceLap = true })
check(lastUpdate.mySlow ~= nil, 'over it on the pace lap is warned')
check(hud() == 'SLOW DOWN: the pace lap speed is 50 MPH (80 KM/H).', 'and said so')
update({ flag = 'green', paceLap = true })

-- ---------------------------------------------------------------------------
-- 5. NOBODY WARNED WHO IS NOT HELD
-- ---------------------------------------------------------------------------
veh.speed = 80 * MPH
SPEED = { v = 50, unit = 'mph', warn = false }
update({ flag = 'yellow', caution = true }, LOCKED)
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
check(lastUpdate.mySlow == nil, 'the warning switched off warns nobody')
check(hud():find('hold position, no overtaking', 1, true) ~= nil
  and hudLine:find('MPH', 1, true) == nil,
  'and the caution line does not name a speed (got ' .. tostring(hudLine) .. ')')
SPEED = { v = 50, unit = 'mph', warn = true }
veh.speed = 40 * MPH
update({ flag = 'yellow', caution = true }, LOCKED)
check(hud() == 'CAUTION - hold position at 50 MPH (80 KM/H), no overtaking. Places are frozen.',
  'with it on, a car under the limit is told the speed to hold (got ' .. tostring(hudLine) .. ')')
update({ flag = 'green' })
veh.speed = 80 * MPH

update({ flag = 'yellow', caution = true }, { status = 'finished', cautionDown = 0 })
frames(1)
update({ flag = 'yellow', caution = true }, { status = 'finished', cautionDown = 0 })
check(lastUpdate.mySlow == nil, 'a finished car is not warned')
update({ flag = 'green' })

-- An older server sends no cautionSpeed: no warning it did not ask for.
update({ flag = 'yellow', caution = true, cautionSpeed = false }, LOCKED)
frames(1)
update({ flag = 'yellow', caution = true, cautionSpeed = false }, LOCKED)
check(lastUpdate.mySlow == nil, 'a server without the setting warns nobody')

print(string.format('caution_speed_client_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
