-- Headless test for THE SAFETY CAR in lua/ge/extensions/raceManager.lua.
--
-- With the server's safety car on (cautionSpeed.leader), a car whose caution
-- place has locked is held to the caution speed only once its row is inPack
-- (tests/safety_car_test.lua says who is). Until then it is free to catch up:
-- no SLOW DOWN, no limiter, and told to close up to the car ahead. In the
-- pack it is held like any locked car; dropped out of it, it is free again.
-- The pace lap holds everyone, except with Leader only: then only the pace
-- leader (its row inPack) is held and the rest are free to close up.
--
-- The vehicle VM is simulated as in tests/speed_limiter_client_test.lua.
--
-- Run from the repo root: lua5.3 tests/safety_car_client_test.lua
local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local notices, handlers = {}, {}
local lastUpdate, hudLine = nil, nil
local VEH_ID = 7
local RM

local vc = { limit = nil, active = false }
local function vmEnv()
  return {
    pcall = pcall, tostring = tostring,
    controller = { mainController = {
      setTopSpeedLimitTemporary = function (v) vc.limit = v end,
      setTopSpeedLimitTemporaryActive = function (a) vc.active = a end,
    } },
    obj = {
      getID = function () return VEH_ID end,
      queueGameEngineLua = function (_, code)
        assert(load(code, 'ge', 't', { raceManager = RM }))()
      end,
    },
  }
end

local veh = { id = VEH_ID, x = 0, y = 0, z = 0, speed = 0 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = 0, y = 1, z = 0 } end
function veh:getVelocity() return { x = 0, y = self.speed, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation() end
function veh:setMeshAlpha() end
function veh:queueLuaCommand(cmd)
  if cmd:find('TopSpeedLimitTemporary', 1, true) then
    assert(load(cmd, 'vm', 't', vmEnv()))()
  end
end

getPlayerVehicle = function () return veh end
be = { getPlayerVehicle = function () return veh end }
getAllVehicles = function () return { veh } end
getObjectByID = function (id) return id == VEH_ID and veh or nil end
MPVehicleGE = {
  isOwn = function (id) return id == VEH_ID end,
  getVehicles = function () return { { ownerID = 1, gameVehicleID = VEH_ID } } end,
}
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt = { getConfig = function () return { parts = {}, vars = {}, configName = 'Stock' } end }
beamng_version = '0.40.5.0'
vec3 = function (x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log = function () end
settings = { getValue = function (key) if key == 'uiUnitLength' then return 'imperial' end end }
guihooks = { trigger = function (e, p)
  if e == 'RaceManagerNotice' then notices[#notices + 1] = p end
  if e == 'RaceManagerUpdate' then lastUpdate = p end
  if e == 'Message' then hudLine = p.msg end
end }
MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function () end
AddEventHandler    = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

package.path = 'lua/ge/extensions/?.lua;' .. package.path
RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

local MPH = 0.44704
local UNDER = 0.45   -- TUNE.LIMIT_UNDER
local SC = { v = 50, unit = 'mph', warn = true, limiter = true, leader = true }
local function update(t, row)
  t.rmProtocol = 2
  t.phase = t.phase or 'racing'
  t.flag = t.flag or 'green'
  if t.cautionSpeed == nil then t.cautionSpeed = SC end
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
local function noticed(msg)
  for _, n in ipairs(notices) do
    if n.msg == msg then return n end
  end
end
local function near(a, b) return a and math.abs(a - b) < 0.01 end
local LOCKED = { cautionDown = 0 }
local PACKED = { cautionDown = 0, inPack = true }

update({})
frames(0.5)

-- ---------------------------------------------------------------------------
-- 1. LOCKED, NOT CAUGHT UP: free to close up
-- ---------------------------------------------------------------------------
veh.speed = 80 * MPH
notices = {}
update({ flag = 'yellow', caution = true }, LOCKED)
frames(1)
update({ flag = 'yellow', caution = true }, LOCKED)
check(vc.active == false, 'locked behind the safety car and not caught up: no limiter')
check(lastUpdate.mySlow == nil, 'and no SLOW DOWN at 80 MPH')
check(lastUpdate.myCatchUp == true, 'the panel is told to catch up')
local n = noticed('CAUTION')
check(n and n.sub == 'Catch up to the car ahead, no overtaking: held at 50 MPH (80 KM/H) once you reach it',
  'the caution notice says to catch up (got ' .. tostring(n and n.sub) .. ')')
check(hud() == 'SAFETY CAR - catch up to the car ahead, no overtaking. You are held at '
  .. '50 MPH (80 KM/H) once you reach it.', 'and so does the HUD (got ' .. tostring(hudLine) .. ')')

-- ---------------------------------------------------------------------------
-- 2. CAUGHT UP: held like any locked car
-- ---------------------------------------------------------------------------
notices = {}
update({ flag = 'yellow', caution = true }, PACKED)
frames(1)
update({ flag = 'yellow', caution = true }, PACKED)
check(vc.active == true and near(vc.limit, 50 * MPH - UNDER),
  'in the pack the limiter holds the caution speed (got ' .. tostring(vc.limit) .. ')')
check(lastUpdate.mySlow ~= nil, 'and a car still over it is told to slow down')
check(lastUpdate.myCatchUp ~= true, 'and no longer to catch up')
n = noticed('CAUGHT UP')
check(n and n.sub == 'Hold position at 50 MPH (80 KM/H), no overtaking - places are frozen',
  'the driver is told they are held now (got ' .. tostring(n and n.sub) .. ')')

-- ---------------------------------------------------------------------------
-- 3. DROPPED OUT OF IT: free again, and told
-- ---------------------------------------------------------------------------
notices = {}
update({ flag = 'yellow', caution = true }, LOCKED)
frames(0.5)
check(vc.active == false, 'out of the pack, the limiter comes off')
check(noticed('CATCH UP') ~= nil, 'and the driver is told to catch up')

-- ---------------------------------------------------------------------------
-- 4. THE LEADER IS IN THE PACK FROM ITS LOCK
-- ---------------------------------------------------------------------------
update({ flag = 'green' })
frames(0.5)
notices = {}
update({ flag = 'yellow', caution = true }, PACKED)
frames(0.5)
check(vc.active == true, 'locked and in the pack on the same push: held at once')
n = noticed('CAUTION')
check(n and n.sub == 'Hold position at 50 MPH (80 KM/H), no overtaking - places are frozen',
  'and told to hold position (got ' .. tostring(n and n.sub) .. ')')
update({ flag = 'green' })
frames(0.5)
check(vc.active == false, 'the green takes it off')

-- ---------------------------------------------------------------------------
-- 5. THE PACE LAP HOLDS EVERYONE, AND THE SWITCH OFF HOLDS EVERY LOCKED CAR
-- ---------------------------------------------------------------------------
update({ flag = 'yellow', pacing = true, paceLap = true })
frames(0.5)
check(vc.active == true, 'the pace lap holds a car with no pack')
update({ flag = 'green' })
frames(0.5)
update({ flag = 'yellow', caution = true,
  cautionSpeed = { v = 50, unit = 'mph', warn = true, limiter = true, leader = false } }, LOCKED)
frames(0.5)
check(vc.active == true, 'with the safety car off, the lock holds the car')
update({ flag = 'green' })
frames(0.5)
-- An older server sends no `leader`: the lock holds it, as before.
update({ flag = 'yellow', caution = true,
  cautionSpeed = { v = 50, unit = 'mph', warn = true, limiter = true } }, LOCKED)
frames(0.5)
check(vc.active == true, 'a server without the setting holds every locked car')
update({ flag = 'green' })

frames(0.5)

-- ---------------------------------------------------------------------------
-- 6. LEADER ONLY: every car but the front one is free the whole caution
-- ---------------------------------------------------------------------------
local ONLY = { v = 50, unit = 'mph', warn = true, limiter = true, leader = true, only = true }
veh.speed = 80 * MPH
notices = {}
update({ flag = 'yellow', caution = true, cautionSpeed = ONLY }, LOCKED)
frames(1)
update({ flag = 'yellow', caution = true, cautionSpeed = ONLY }, LOCKED)
check(vc.active == false, 'leader only: a locked car behind the leader has no limiter')
check(lastUpdate.mySlow == nil, 'and no SLOW DOWN at 80 MPH')
n = noticed('CAUTION')
check(n and n.sub == 'Only the leader is held: close up, no overtaking',
  'the caution notice says only the leader is held (got ' .. tostring(n and n.sub) .. ')')
check(hud() == 'CAUTION - only the leader is held to 50 MPH (80 KM/H). Close up to the car ahead, '
  .. 'no overtaking.', 'and so does the HUD (got ' .. tostring(hudLine) .. ')')
-- The leader pits and we went by: we lead the field now.
notices = {}
update({ flag = 'yellow', caution = true, cautionSpeed = ONLY }, PACKED)
frames(1)
check(vc.active == true and near(vc.limit, 50 * MPH - UNDER), 'the front car is held')
n = noticed('YOU LEAD THE FIELD')
check(n and n.sub == 'You lead the field: hold 50 MPH (80 KM/H), the field closes up behind you',
  'and told it leads the field (got ' .. tostring(n and n.sub) .. ')')
notices = {}
update({ flag = 'yellow', caution = true, cautionSpeed = ONLY }, LOCKED)
frames(0.5)
check(vc.active == false and noticed('FREE TO CLOSE UP') ~= nil,
  'passed back: free again, and told so')
update({ flag = 'green' })

frames(0.5)

-- ---------------------------------------------------------------------------
-- 7. LEADER ONLY ON THE PACE LAP: the leader held, the field free
-- ---------------------------------------------------------------------------
local PACE = { flag = 'yellow', pacing = true, paceLap = true, cautionSpeed = ONLY }
local function pace(row)
  local t = {}
  for k, v in pairs(PACE) do t[k] = v end
  update(t, row)
end
veh.speed = 80 * MPH
notices = {}
pace({})
frames(1)
pace({})
check(vc.active == false, 'pace lap, leader only: a car behind the leader has no limiter')
check(lastUpdate.mySlow == nil, 'and no SLOW DOWN at 80 MPH')
check(lastUpdate.myPaceFree == true, 'the panel shows it free to close up')
n = noticed('PACE LAP')
check(n and n.sub == 'Only the leader is held: close up, no overtaking',
  'the pace lap notice says only the leader is held (got ' .. tostring(n and n.sub) .. ')')
check(hud() == 'PACE LAP - only the leader is held to 50 MPH (80 KM/H). Close up, no overtaking. '
  .. 'GET READY comes before the green.', 'and so does the HUD (got ' .. tostring(hudLine) .. ')')
-- The pole sitter retires and we lead the pace lap now.
notices = {}
veh.speed = 40 * MPH
pace({ inPack = true })
frames(1)
check(vc.active == true and near(vc.limit, 50 * MPH - UNDER), 'the pace leader is held')
check(lastUpdate.myPaceFree == nil, 'and not shown free')
n = noticed('YOU LEAD THE FIELD')
check(n and n.sub == 'You lead the field: hold 50 MPH (80 KM/H), the field closes up behind you',
  'and told it leads the field (got ' .. tostring(n and n.sub) .. ')')
check(hud() == 'PACE LAP - you lead the field: hold 50 MPH (80 KM/H). GET READY comes before the green.',
  'the HUD says so (got ' .. tostring(hudLine) .. ')')
notices = {}
pace({})
frames(0.5)
check(vc.active == false and noticed('FREE TO CLOSE UP') ~= nil, 'no longer the leader: free, and told so')
update({ flag = 'green' })
frames(0.5)
check(vc.active == false, 'the green takes it off')
-- The leader from the release push.
notices = {}
pace({ inPack = true })
frames(0.5)
check(vc.active == true, 'on pole: held from the release')
n = noticed('PACE LAP')
check(n and n.sub == 'You lead the field: hold 50 MPH (80 KM/H), the field closes up behind you',
  'and told it leads the field (got ' .. tostring(n and n.sub) .. ')')
check(noticed('YOU LEAD THE FIELD') == nil, 'with no second notice on the release')
update({ flag = 'green' })
frames(0.5)
-- Warn off: nobody is held, so nobody is told the leader is.
notices = {}
update({ flag = 'yellow', pacing = true, paceLap = true,
  cautionSpeed = { v = 50, unit = 'mph', warn = false, limiter = true, leader = true, only = true } })
frames(0.5)
n = noticed('PACE LAP')
check(n and n.sub == 'Hold position - 50 MPH (80 KM/H)', 'warn off: the plain pace lap notice (got '
  .. tostring(n and n.sub) .. ')')
check(lastUpdate.myPaceFree == nil, 'and no free badge')
update({ flag = 'green' })
frames(0.5)

print(string.format('safety_car_client_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
