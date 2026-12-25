-- Headless test for PLACE MODE (nudge) in lua/ge/extensions/raceManager/placemode.lua: moving and
-- turning placed gates with the mouse from free cam.
--
-- Run from the repo root: lua5.3 tests/nudge_test.lua
--
-- Two things are being protected here, and the second is the reason this file
-- exists at all.
--
-- THE MATHS. Picking a gate off a camera ray, turning a heading without letting
-- it drift off the unit circle, and moving a gate across terrain while keeping
-- the height it was authored at. All of it is testable without a game.
--
-- THE WIRING. `nudge` is one table reached from the frame loop, from the
-- drawing, and from pushRouteState, and all three of those run ABOVE the point
-- where it would naturally be defined. A local declared too late is not an
-- error in Lua: it silently becomes a nil GLOBAL, the file compiles, every test
-- that does not actually call the code passes, and the mod dies the first time
-- somebody drags a gate. That already happened once while this was being
-- written. So the frame loop is driven here with the editor open, which is what
-- makes the reference real.

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- ---------------------------------------------------------------------------
-- Engine stubs
-- ---------------------------------------------------------------------------
local sent, hooks, handlers = {}, {}, {}
local routeState = nil
local VEH_ID = 7

-- The mouse, as ui_imgui reports it.
local mouse = { clicked = false, down = false, released = false, wheel = 0,
                wantUi = false, ctrl = false, shift = false }
ui_imgui = {
  IsMouseClicked  = function () return mouse.clicked end,
  IsMouseDown     = function () return mouse.down end,
  IsMouseReleased = function () return mouse.released end,
  GetIO = function ()
    return { WantCaptureMouse = mouse.wantUi, MouseWheel = mouse.wheel,
             KeyCtrl = mouse.ctrl, KeyShift = mouse.shift }
  end,
}

-- Where the cursor ray starts, where it points, and what it lands on. The
-- engine gives these as two separate calls and the mod uses both: the ray to
-- pick a gate out of the air, the raycast to find the ground under the cursor.
local ray = { pos = { x = 0, y = 0, z = 50 }, dir = { x = 0, y = 1, z = 0 } }
local rayHit = { pos = { x = 0, y = 0, z = 0 }, normal = { x = 0, y = 0, z = 1 } }
getCameraMouseRay = function () return ray end
cameraMouseRayCast = function () return rayHit end
-- REAL TERRAIN, not a constant. The old stub returned 50 whatever it was asked,
-- which with a probe that starts above the query point reports the ground as
-- being exactly where you asked about -- so every height test would pass against
-- a world with no shape at all.
--
-- `terrainAt` is the map: flat at z = 0 by default, and tests set it to a
-- function to build a slope or a ledge.
local terrainAt = function (x, y) return 0 end
-- OVERHEAD GEOMETRY: a roof, a bridge deck, a tree canopy. Returns nil where
-- there is nothing above. The world needs this to have a shape a ground probe
-- can get WRONG -- with ground alone, a probe that starts high and takes the
-- first hit looks identical to one that starts at the point, which is exactly
-- why the sky bug got through.
local ceilingAt = function (x, y) return nil end
castRayStatic = function (origin, dir, maxDist)
  maxDist = maxDist or math.huge
  local best = nil
  local ceil = ceilingAt(origin.x, origin.y)
  -- A downward ray hits the ceiling only if it STARTS above it.
  if ceil and origin.z > ceil then best = origin.z - ceil end
  local g = terrainAt(origin.x, origin.y)
  local toGround = origin.z - g
  if toGround >= 0 and (best == nil or toGround < best) then best = toGround end
  if best == nil or best > maxDist then return maxDist end
  return best
end

-- THE CURSOR, REACHED THE WAY THE GAME REACHES IT.
--
-- There is no `core_canvas` global in BeamNG. The helpers live in
-- lua/ge/client/canvas.lua, which is not an extension: the game does
-- require('client/canvas') and so must the mod. The first build of nudge mode
-- checked for a core_canvas that has never existed, so the mode refused to start
-- with "needs a newer BeamNG build" on a build that had everything it needed.
--
-- The stub is a require() hook rather than a global for exactly that reason: a
-- test that invents the API it is testing against proves nothing about the game.
local cursorShown = nil
local canvasModule = {
  showCursor = function () cursorShown = true end,
  hideCursor = function () cursorShown = false end,
}
local requiredCanvas = 0
local realRequire = require
require = function (name)
  if name == 'client/canvas' then
    requiredCanvas = requiredCanvas + 1
    return canvasModule
  end
  return realRequire(name)
end
-- The raw engine call canvas.lua wraps, and the fallback when the module is not
-- reachable. Recorded so the fallback can be tested on its own.
local locked = nil
lockMouse = function (v) locked = v end

-- The Canvas, for the "was the cursor already free" probe. BeamNG has no
-- Lua-side getter for this, so the mod asks the Torque object and copes with
-- not being answered. cursorOn = nil makes the probe fail, which is the real
-- world on a build without isCursorOn and the case that matters most.
local cursorOn = nil
scenetree = {
  findObject = function (name)
    if name ~= 'Canvas' then return nil end
    if cursorOn == nil then return nil end
    return { isCursorOn = function () return cursorOn end }
  end,
}

local veh = { id = VEH_ID, x = 0, y = 0, z = 0 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = 0, y = 1, z = 0 } end
function veh:getVelocity() return { x = 0, y = 0, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z) self.x, self.y, self.z = x, y, z end
function veh:queueLuaCommand() end
function veh:setMeshAlpha() end
function veh:getSpawnWorldOOBB() return nil end

getPlayerVehicle = function () return veh end
be = { getPlayerVehicle = function () return veh end, enterVehicle = function () end }
getAllVehicles = function () return { veh } end
getObjectByID = function (id) return id == VEH_ID and veh or nil end
MPVehicleGE = {
  isOwn = function (id) return id == VEH_ID end,
  getVehicles = function () return { { ownerID = 1, gameVehicleID = VEH_ID } } end,
}
core_vehicleBridge = { executeAction = function () end }
core_input_actionFilter = { setGroup = function () end, addAction = function () end }
core_vehicle_partmgmt = { getConfig = function () return { parts = {}, vars = {} } end }
core_vehicles = { removeCurrent = function () end }
beamng_version = '0.39.4.0'

local V = {}
V.__index = V
V.__add = function (a, b) return setmetatable({ x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, V) end
V.__mul = function (a, s) return setmetatable({ x = a.x * s, y = a.y * s, z = a.z * s }, V) end
vec3 = function (x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V) end
quat = function (x, y, z, w) return { x = x, y = y, z = z, w = w } end
log = function () end
guihooks = { trigger = function (e, p)
  hooks[#hooks + 1] = { event = e, payload = p }
  if e == 'RaceManagerRoute' then routeState = p end
end }
ColorF = function () return {} end
ColorI = function () return {} end
String = function (s) return s end
debugDrawer = {
  drawCylinder = function () end,
  drawTextAdvanced = function () end,
  drawSphere = function () end,
  drawLine = function () end,
  drawQuadSolid = function () end,
}
MPGameNetwork = {}
MPConfig = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

-- The extension `require`s its modules (raceManager/derby, and more to come),
-- so the headless harness has to be able to find them the way the game can.
-- One line, and it is what makes a split file testable at all.
package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

local function frame() RM.onUpdate(1 / 60) end
-- A panel arrow held for `n` frames, as the panel holds one: the press, then a
-- keep-alive every 0.2 s. Not released: holdArrow does that.
local function heldFrames(dir, n)
  for k = 1, n do
    frame()
    if k % 12 == 0 then RM.nudgeLiftHold(dir) end
  end
end
local function holdArrow(dir, seconds)
  RM.nudgeLiftHold(dir)
  heldFrames(dir, math.floor(seconds * 60 + 0.5))
  RM.nudgeLiftHold(0)
end
local function serverState(t) t.rmProtocol = 2; t.raceTime = 0; handlers['RM_Update'](t) end
local function gates() return (routeState or {}).waypoints or {} end

-- Point the cursor ray at a spot on flat ground, from 50 meters up and behind.
local function aimAt(x, y)
  ray.pos = { x = x, y = y - 50, z = 50 }
  local d = math.sqrt(50 * 50 + 50 * 50)
  ray.dir = { x = 0, y = 50 / d, z = -50 / d }
  rayHit.pos = { x = x, y = y, z = 0 }
end
local function clickAt(x, y)
  aimAt(x, y)
  mouse.clicked, mouse.down, mouse.released = true, true, false
  frame()
  mouse.clicked = false
end
local function ctrlClickAt(x, y)
  aimAt(x, y)
  mouse.ctrl = true
  mouse.clicked, mouse.down, mouse.released = true, true, false
  frame()
  mouse.clicked, mouse.down, mouse.ctrl = false, false, false
end
local function dragTo(x, y)
  aimAt(x, y)
  mouse.clicked, mouse.down, mouse.released = false, true, false
  frame()
end
local function letGo()
  mouse.down, mouse.released = false, true
  frame()
  mouse.released = false
end

-- A three-gate circuit, 100 meters apart on the Y axis, all facing +Y.
RM.setEditorTarget('main')
for i = 1, 3 do
  veh.x, veh.y, veh.z = 0, i * 100, 0
  RM.editorAdd()
end
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {},
  youAreAdmin = true })
RM.setEditorOpen(true)

-- ===========================================================================
-- The mode is off until it is asked for, and the mouse stays the camera's
-- ===========================================================================
frame()
check(cursorShown == nil, 'nothing touches the cursor before the mode is turned on')
check(routeState and routeState.nudgeOn == false, 'and the UI is told the mode is off')

clickAt(0, 100)
check(gates()[1].y == 100, 'a click with the mode off moves nothing')

-- ===========================================================================
-- Turning it on borrows the mouse. Turning it off gives it back.
-- ===========================================================================
RM.setNudgeMode(true)
check(cursorShown == true, 'the cursor is released so the camera stops eating the mouse')
check(routeState and routeState.nudgeOn == true, 'and the UI is told')

check(requiredCanvas > 0,
  "the cursor comes from require('client/canvas'), the path the game itself "
    .. 'uses: there is no core_canvas global and never has been')

-- TAKING THE CURSOR BACK IS THE DANGEROUS DIRECTION.
--
-- The first build locked the mouse to the camera on every exit. An admin who
-- already had a free cursor -- which they must have had, because clicking the
-- Nudge button needs one -- turned the mode off and could no longer click
-- anything at all, including the button to turn it back on. Reported live.
--
-- Three cases, and only one of them re-locks.

-- 1. The probe cannot answer (no isCursorOn on this build). Not knowing means
--    leaving the cursor alone: a free cursor costs a keypress on the player's
--    own camera toggle, a captured one costs them the whole UI.
cursorShown = nil
RM.setNudgeMode(false)
check(cursorShown ~= false,
  'with no way to tell what the cursor was, turning the mode off LEAVES IT '
    .. 'FREE rather than guessing and stranding the admin')

-- 2. The probe says the cursor was already free. It was not ours, so it stays.
cursorOn = true
RM.setNudgeMode(true)
check(cursorShown == true, 'the mode still releases the cursor on the way in')
cursorShown = nil
RM.setNudgeMode(false)
check(cursorShown ~= false,
  'a cursor that was already free before the mode is left free after it')

-- 3. The probe says the cursor was locked to the camera. That one we took, so
--    that one we give back.
cursorOn = false
RM.setNudgeMode(true)
cursorShown = nil
RM.setNudgeMode(false)
check(cursorShown == false,
  'a cursor taken FROM the camera is handed back to it')
cursorOn = nil

-- The refusal has to name what is actually missing. "Needs a newer build" sent
-- somebody looking for a game update to fix a typo in this file.
local status = RM.nudgeStatus()
check(status.usable == true, 'the mode reports itself usable with the real API present')
check(status.imgui and status.rayCast and status.canvas,
  'and names each piece it resolved, so a refusal can be diagnosed from the console')

-- Closing the editor has to hand it back too, or the camera stops answering
-- with nothing on screen to explain why.
cursorOn = false
RM.setNudgeMode(true)
cursorShown = nil
RM.setEditorOpen(false)
check(cursorShown == false,
  'closing the editor ends the mode and returns the mouse it borrowed')
RM.setEditorOpen(true)
cursorOn = nil

-- ===========================================================================
-- Pick, drag, drop
-- ===========================================================================
RM.setNudgeMode(true)
clickAt(0, 200)
check(routeState and routeState.nudgeSel == 2,
  'clicking near a gate selects it, by its CENTER: two overlapping rectangles '
    .. 'are exactly where a generous pick radius chooses the wrong one')

dragTo(40, 240)
local g = gates()[2]
check(g and math.abs(g.x - 40) < 0.01 and math.abs(g.y - 240) < 0.01,
  'dragging moves the selected gate to the ground under the cursor')
check(gates()[1].y == 100 and gates()[3].y == 300, 'and moves nothing else')

letGo()
dragTo(400, 400)
check(math.abs(gates()[2].x - 40) < 0.01,
  'a drag after the button is released moves nothing: the grab has to be held')

-- A click on empty ground drops the selection rather than grabbing whatever was
-- nearest. Clicking away from everything means "nothing", not "the far end".
clickAt(900, 900)
-- A CLICK THAT PICKS NOTHING NOW KEEPS THE SELECTION.
--
-- It used to clear it, and that grayed the panel's movement buttons out the
-- moment one was pressed: the HUD app is a CEF overlay, so a button press
-- arrives here as a world click too, the ray behind the panel hits no gate, and
-- the gate being worked on was dropped. Pressing Up disabled Up.
--
-- A miss is ambiguous anyway -- the panel, a mis-aim, a gate behind another --
-- and none of them are a request to forget what is being edited.
check(routeState and routeState.nudgeSel ~= nil,
  'clicking well away from every gate KEEPS the selection')

-- ===========================================================================
-- The scroll wheel turns the gate it has hold of
-- ===========================================================================
clickAt(40, 240)
letGo()
local before = gates()[2]
check(math.abs(before.hx) < 1e-6 and math.abs(before.hy - 1) < 1e-6,
  'the gate starts facing +Y, as it was placed')

mouse.wheel = 1
frame()
mouse.wheel = 0
local after = gates()[2]
check(math.abs(after.hy - 1) > 1e-6, 'one scroll notch turns the heading')
check(math.abs(math.sqrt(after.hx ^ 2 + after.hy ^ 2) - 1) < 1e-9,
  'and the heading stays a UNIT vector: a heading that has drifted off the unit '
    .. 'circle silently changes how wide the gate tests')

-- Turning is reversible, and 72 notches of 5 degrees is a full circle back to
-- where it started. Drift shows up here if the renormalize is ever dropped.
for _ = 1, 71 do mouse.wheel = 1; frame() end
mouse.wheel = 0
local round = gates()[2]
check(math.abs(round.hx) < 1e-6 and math.abs(round.hy - 1) < 1e-6,
  '72 notches of five degrees comes back to exactly where it started')

-- ===========================================================================
-- Ctrl+click places a gate, which is what makes a long track fast
-- ===========================================================================
RM.setNudgeMode(false)
RM.setNudgeMode(true)
clickAt(900, 900)                       -- drop any selection first
local before = #gates()
ctrlClickAt(0, 500)
check(#gates() == before + 1, 'ctrl+click on open ground places a gate')
local placed = gates()[#gates()]
check(placed and math.abs(placed.x - 0) < 0.01 and math.abs(placed.y - 500) < 0.01,
  'exactly where the cursor hit the ground')

-- A click has no direction of its own, so the gate takes the one the route is
-- already traveling. Clicking along a road in order is then a route that faces
-- the way the road goes, which is the entire reason this beats driving.
check(placed and math.abs(placed.hy - 1) < 1e-6 and math.abs(placed.hx) < 1e-6,
  'facing the way the route travels: from the previous gate toward this point')

local sideways = #gates()
ctrlClickAt(200, 500)                   -- due east of the last one
local east = gates()[#gates()]
check(#gates() == sideways + 1, 'and again')
check(east and math.abs(east.hx - 1) < 1e-6 and math.abs(east.hy) < 1e-6,
  'a gate placed east of the last one faces east, not north')

-- Placing must not also pick and drag. Placing a gate and then instantly
-- dragging it off the point it was placed at is not what anybody meant.
local wherePlaced = { x = east.x, y = east.y }
dragTo(700, 700)
local still = gates()[#gates()]
check(math.abs(still.x - wherePlaced.x) < 0.01 and math.abs(still.y - wherePlaced.y) < 0.01,
  'the click that placed it did not also start a drag')
letGo()

-- ===========================================================================
-- With a gate picked, a placement goes in AFTER it
-- ===========================================================================
-- A gap noticed halfway round used to cost every gate placed since. It goes
-- through the ordinary insert path, so the branch slot shifting that comes with
-- it happens exactly once, in the code that already knew how.
clickAt(0, 100)                         -- pick gate 1
check(routeState.nudgeSel == 1, 'gate 1 picked')
local total = #gates()
ctrlClickAt(0, 150)
check(#gates() == total + 1, 'the gate is placed')
check(math.abs(gates()[2].y - 150) < 0.01,
  'INSERTED after the picked gate, not appended to the end')
-- Gate 2 was dragged to (40, 240) earlier in this file, so that is what the new
-- gate lands in front of.
check(math.abs(gates()[1].y - 100) < 0.01 and math.abs(gates()[3].y - 240) < 0.01,
  'and the gates either side keep their order')
check(routeState.nudgeSel == 2, 'the new gate is the picked one, ready to turn')

-- ===========================================================================
-- Delete removes the picked gate and picks nothing
-- ===========================================================================
local n = #gates()
RM.nudgeDelete()
for _ = 1, 5 do frame() end   -- past the panel-click grace
check(#gates() == n - 1, 'delete removes the picked gate')
check(math.abs(gates()[2].y - 240) < 0.01, 'and the one after it closes up')
check(routeState.nudgeSel == nil, 'nothing is picked afterwards')
RM.nudgeDelete()
for _ = 1, 5 do frame() end   -- past the panel-click grace
check(#gates() == n - 1, 'delete with nothing picked does nothing')

-- ===========================================================================
-- A UI panel under the cursor keeps its clicks
-- ===========================================================================
clickAt(0, 300)
local sel = routeState.nudgeSel
mouse.wantUi = true
clickAt(0, 100)
check(routeState.nudgeSel == sel,
  'a click the HUD app wants is not also a gate pick: the admin is pressing '
    .. 'buttons with this same cursor')
mouse.wantUi = false

-- ===========================================================================
-- Nudge mode never touches a live session
-- ===========================================================================
-- Off first: setNudgeMode is a no-op when the state already matches, so the
-- probe would not be re-read and this would be testing the previous entry.
RM.setNudgeMode(false)
cursorOn = false
RM.setNudgeMode(true)
cursorShown = nil
serverState({ phase = 'racing', totalLaps = 3, maxResets = -1, drivers = {},
  youAreAdmin = true })
frame()
check(cursorShown == false, 'a session starting ends the mode and returns the mouse')
cursorOn = nil
local held = gates()[2] and gates()[2].y
clickAt(0, 100)
dragTo(500, 500)
check(gates()[2] and gates()[2].y == held,
  'and no gate moves while a race is running')

-- ===========================================================================
-- Drive and place still works, unchanged
-- ===========================================================================
serverState({ phase = 'waiting', totalLaps = 3, maxResets = -1, drivers = {},
  youAreAdmin = true })
local n = #gates()
veh.x, veh.y, veh.z = 12, 34, 0
RM.editorAdd()
check(#gates() == n + 1, 'driving to a spot and placing a gate is untouched')
local last = gates()[#gates()]
check(math.abs(last.x - 12) < 1e-6 and math.abs(last.y - 34) < 1e-6,
  'and it still lands exactly where the car is standing')

-- ===========================================================================
-- GATES MUST CLEAR THE GROUND, AND MUST BE RECOVERABLE WHEN THEY DO NOT
-- ===========================================================================
-- Reported from a live night on uneven terrain: ctrl+clicked checkpoints ended
-- up under the map, no control in the editor could raise them, and a Last
-- Checkpoint reset onto one spawned the car half buried and sometimes sideways.
-- Three separate faults, one symptom.

-- --- 1. A CLICKED GATE SITS AT DRIVING HEIGHT, NOT ON THE DIRT ---------------
-- The raycast lands ON the terrain. A gate placed by DRIVING takes the car's
-- origin, which is about half a meter up, so a clicked gate used to sit lower
-- than a driven one on the same piece of road.
RM.setEditorTarget('main')
RM.editorClear()
RM.setNudgeMode(true)
frame()
check(routeState and routeState.nudgeOn == true, 'nudge mode is on for these cases')
terrainAt = function (x, y) return 0 end
veh.x, veh.y, veh.z = 0, 0, 0
RM.editorAdd()                       -- a driven gate, to anchor the route
ctrlClickAt(0, 100)
local g = gates()
check(#g == 2, 'the clicked gate is placed')
check(g[2] and g[2].z >= 0.49,
  'a clicked gate clears the ground rather than sitting on it (z='
    .. tostring(g[2] and g[2].z) .. ')')

-- On a SLOPE, where the bug actually bit: the ground under the click is not the
-- ground the ray started from.
terrainAt = function (x, y) return y * 0.1 end     -- rises 1 in 10 along +Y
-- The cursor raycast lands ON the terrain, so the hit carries the terrain height
-- at that spot. aimAt writes a flat z, which no real hit ever would.
local realHit = function (x, y)
  aimAt(x, y)
  rayHit.pos = { x = x, y = y, z = terrainAt(x, y) }
end
realHit(0, 200)
mouse.ctrl = true
mouse.clicked, mouse.down, mouse.released = true, true, false
frame()
mouse.clicked, mouse.down, mouse.ctrl = false, false, false
g = gates()
check(#g == 3, 'a gate is placed on the slope')
check(g[3] and g[3].z >= 20.49,
  'and it clears the sloping ground under it, not the flat it was aimed from (z='
    .. tostring(g[3] and g[3].z) .. ')')

-- --- 2. SHIFT+SCROLL RAISES AND LOWERS A SELECTED GATE ----------------------
-- The Gate size sliders set HEIGHT and DEPTH, which is how far a gate extends up
-- and down from where it sits. Neither moves it. Before this there was no
-- control at all that changed a gate's z, so a buried gate was permanent.
terrainAt = function (x, y) return 0 end
RM.editorClear()
veh.x, veh.y, veh.z = 0, 0, 0
RM.editorAdd()
clickAt(0, 0)                         -- select it
local before = gates()[1] and gates()[1].z
mouse.shift, mouse.wheel = true, 10   -- a meter, clear of the ground floor
frame()
mouse.wheel = 0
local after = gates()[1] and gates()[1].z
check(before ~= nil and after ~= nil and after > before,
  'shift+scroll up raises the selected gate (' .. tostring(before)
    .. ' -> ' .. tostring(after) .. ')')

mouse.wheel = -2
frame()
mouse.wheel = 0
local lowered = gates()[1] and gates()[1].z
check(lowered ~= nil and lowered < after, 'and shift+scroll down lowers it again')

-- It cannot be used to bury one: the floor is the same ground clearance every
-- placement path uses.
mouse.wheel = -100
frame()
mouse.wheel = 0
mouse.shift = false
local floored = gates()[1] and gates()[1].z
check(floored ~= nil and floored >= 0.49,
  'and it stops at ground clearance rather than digging the gate in (z='
    .. tostring(floored) .. ')')

-- Plain scroll still turns rather than lifts, which is the control it shares.
local turnedFrom = gates()[1] and gates()[1].hy
mouse.wheel = 3
frame()
mouse.wheel = 0
check(gates()[1] and gates()[1].z == floored,
  'plain scroll does NOT move the gate vertically')
check(gates()[1] and gates()[1].hy ~= turnedFrom, 'it still turns it')

-- --- 3. AN INSERTED GATE FACES THE WAY THE ROUTE GOES THERE ------------------
-- A clicked gate takes its heading from the gate BEFORE it. With a gate selected
-- the click is an INSERT, and the heading used to be read off the last gate on
-- the route instead -- so a gate inserted into the middle of a lap was aimed at
-- wherever the lap happened to finish. That is the car standing sideways across
-- the track on a reset.
RM.editorClear()
for i = 1, 3 do
  veh.x, veh.y, veh.z = 0, i * 100, 0
  veh.hx, veh.hy = 0, 1
  RM.editorAdd()
end
-- Gate 3 is the last one. Select gate 1 and insert after it, far off to the
-- side: reading gate 3 would aim the new gate back down the route.
clickAt(0, 100)
ctrlClickAt(0, 150)
g = gates()
check(#g == 4, 'the gate is inserted rather than appended')
check(g[2] ~= nil and g[2].hy > 0.9,
  'and faces the way the route travels THERE (+Y), not back toward the end of '
    .. 'the lap (hy=' .. tostring(g[2] and g[2].hy) .. ')')

-- ===========================================================================
-- THE GROUND UNDER A GATE IS UNDER IT, NOT ABOVE IT
-- ===========================================================================
-- Reported from a live session with a screenshot of a checkpoint hanging in the
-- sky: "my checkpoints sometimes fly into the sky and I can't retrieve them".
--
-- The first ground probe started fifty meters ABOVE the gate and took the first
-- surface on the way down. That is not the ground, it is whatever is HIGHEST in
-- the column: a bridge deck, a roof, a tree canopy. liftAboveGround then
-- teleported the gate up onto it -- and because that function only ever raises,
-- the bogus surface became the floor shift+scroll clamped against, so the gate
-- could not be brought back down either.
RM.setEditorTarget('main')
RM.editorClear()
RM.setNudgeMode(true)
frame()
terrainAt = function (x, y) return 0 end
ceilingAt = function (x, y) return 40 end     -- a roof forty meters up, everywhere

veh.x, veh.y, veh.z = 0, 0, 0.5
RM.editorAdd()
frame()
local g = gates()
check(#g == 1, 'a gate is placed under the roof')
check(g[1] and g[1].z < 5,
  'and stays down where it was put, not lifted onto the roof above it (z='
    .. tostring(g[1] and g[1].z) .. ')')

-- Nudging it must not send it up there either.
clickAt(0, 0)
mouse.shift, mouse.wheel = true, -4
frame()
mouse.wheel, mouse.shift = 0, false
check(gates()[1] and gates()[1].z < 5,
  'and shift+scroll DOWN lowers it rather than clamping to the roof (z='
    .. tostring(gates()[1] and gates()[1].z) .. ')')
check(gates()[1] and gates()[1].z >= 0.49, 'while still clearing the actual ground')
letGo()   -- clickAt leaves the button held; the drag path is live until this

-- A genuinely BURIED gate is still rescued, which is the case the probe from
-- above was written for in the first place.
RM.editorClear()
ceilingAt = function (x, y) return nil end
terrainAt = function (x, y) return 0 end
-- Clicked, not driven: driving places a gate exactly where the car is, and a car
-- cannot be underground. Clicking can put one there, and that is the case the
-- rescue probe exists for.
rayHit.pos = { x = 0, y = 0, z = -8 }
aimAt(0, 0)
rayHit.pos = { x = 0, y = 0, z = -8 }   -- aimAt flattens it; a real hit would not
mouse.ctrl = true
mouse.clicked, mouse.down, mouse.released = true, true, false
frame()
mouse.clicked, mouse.down, mouse.ctrl = false, false, false
check(gates()[1] and gates()[1].z >= 0.49,
  'a gate clicked below the surface is lifted out of it (z='
    .. tostring(gates()[1] and gates()[1].z) .. ')')

-- A gate legitimately up ON the roof keeps its height: the probe finds the roof
-- BELOW it and leaves it alone.
RM.editorClear()
ceilingAt = function (x, y) return 40 end
veh.x, veh.y, veh.z = 0, 0, 40.5
RM.editorAdd()
frame()
check(gates()[1] and gates()[1].z > 39,
  'a gate up on a bridge or roof is not dropped to the ground below it (z='
    .. tostring(gates()[1] and gates()[1].z) .. ')')

-- A DRAG THAT CATCHES THE HORIZON IS IGNORED, not followed. The cursor ray
-- lands on whatever it hits, and near the skyline that is terrain kilometers
-- away -- somewhere an admin cannot see the gate, let alone drag it back.
RM.editorClear()
ceilingAt = function (x, y) return nil end
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.editorAdd()
frame()
clickAt(0, 0)
local before = gates()[1] and gates()[1].x
dragTo(9000, 9000)
check(gates()[1] and gates()[1].x == before,
  'a drag beyond reach leaves the gate where it was')
-- The excursion re-anchors the grab, so the drag resumes from where the cursor
-- actually is rather than coming back as one enormous accumulated jump.
dragTo(9020, 9000)
check(gates()[1] and math.abs(gates()[1].x - (before + 20)) < 1,
  'and normal dragging resumes from there (x='
    .. tostring(gates()[1] and gates()[1].x) .. ')')
letGo()

-- A DRAG ACROSS TREES MUST NOT CLIMB THEM.
--
-- The cursor raycast stops at the first thing it meets, which over woodland is
-- the CANOPY. Taking the gate's new height from that hit lifted it to treetop
-- level and left it there -- reported from a live session, and the same class of
-- mistake the ground probe made. The destination ground is probed from the
-- gate's own height instead, which is already under the canopy.
RM.editorClear()
terrainAt = function (x, y) return 0 end
ceilingAt = function (x, y) return (y > 50) and 25 or nil end   -- a wood beyond y=50
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.editorAdd()
frame()
-- Raise it first, so the test can tell "kept its height" from "happened to be
-- near the ground anyway".
clickAt(0, 0)
holdArrow(1, 2.5)
local raised = gates()[1] and gates()[1].z
check(raised and raised > 3, 'the gate is lifted well clear of the ground')
-- A panel press cancels any drag in flight and suppresses world clicks briefly,
-- so let that pass before dragging. Re-grab afterwards.
for _ = 1, 5 do frame() end
clickAt(0, 0)
-- Drag it into the wood. The raycast would land on the canopy at z=25; the drag
-- never asks it.
rayHit.pos = { x = 0, y = 100, z = 25 }
aimAt(0, 100)
rayHit.pos = { x = 0, y = 100, z = 25 }
mouse.clicked, mouse.down, mouse.released = false, true, false
frame()
-- Well into the wood. Not asserted to the meter: the grab plane was taken at the
-- gate's height before it was lifted, so the travel carries a small constant
-- offset. What this case is about is the HEIGHT below, not the landing spot.
check(gates()[1] and gates()[1].y > 50, 'the drag moves it into the wood (y='
  .. tostring(gates()[1] and gates()[1].y) .. ')')
check(gates()[1] and math.abs(gates()[1].z - raised) < 0.01,
  'and it KEEPS the height it was dragged at: neither climbing the trees nor '
    .. 'dropping to the floor (z=' .. tostring(gates()[1] and gates()[1].z) .. ')')
letGo()

-- THE BUTTONS step what shift+scroll steps, and floor the same way. Reported:
-- "without a scroll wheel the up and down arrows move the grid position too far
-- up with each click", and the step "should apply to gates as well".
ceilingAt = function (x, y) return nil end
clickAt(0, 100)
local function gz() return gates()[1] and gates()[1].z or 0 end
local before = gz()
RM.nudgeLift(1)
check(math.abs(gz() - before - 0.1) < 1e-6, 'one Up press raises a gate 0.1 m (moved '
  .. (gz() - before) .. ')')
before = gz()
mouse.shift = true
mouse.wheel = 1; frame(); mouse.wheel = 0
mouse.shift = false
check(math.abs(gz() - before - 0.1) < 1e-6, 'and one shift+scroll notch the same')

-- HELD, it keeps going and speeds up: "the longer the hold on the arrow the
-- faster it moves so its not so tedious".
before = gz()
RM.nudgeLiftHold(1)
check(math.abs(gz() - before - 0.1) < 1e-6, 'a held arrow steps once at once')
heldFrames(1, 20)                      -- a third of a second: still one step
check(math.abs(gz() - before - 0.1) < 1e-6, 'and waits a moment before it repeats, so a click is one step')
local t0 = gz()
heldFrames(1, 60)
local firstSecond = gz() - t0
local t1 = gz()
heldFrames(1, 60)
local secondSecond = gz() - t1
check(firstSecond > 0.3, 'then it keeps rising while held (' .. firstSecond .. ' m)')
check(secondSecond > firstSecond * 1.5,
  'and faster the longer it is held (' .. firstSecond .. ' then ' .. secondSecond .. ' m)')
RM.nudgeLiftHold(0)
local released = gz()
for _ = 1, 30 do frame() end
check(gz() == released, 'and stops dead on release')
-- A release the panel never sent (focus lost): the keep-alive stops, so does it.
RM.nudgeLiftHold(1)
for _ = 1, 120 do frame() end
local orphan = gz()
for _ = 1, 30 do frame() end
check(gz() == orphan, 'a hold the panel stops repeating ends by itself')
check(orphan - released < 1, 'within the keep-alive timeout (' .. (orphan - released) .. ' m)')
-- Held down, it floors at ground clearance.
holdArrow(-1, 10)
check(gz() >= 0.49 and gz() < 0.51,
  'and Down stops at ground clearance rather than burying it (z=' .. gz() .. ')')
letGo()

-- A CLICK PICKS. IT DOES NOT MOVE.
--
-- `dragging` is set on the frame the button goes down, and the move used to run
-- on that same frame with that same cursor hit -- so picking a gate teleported
-- it to wherever the ray landed. The ray does not stop on the gate (a debug
-- drawing has no collision), it carries on to the ground behind it, which from
-- any raised camera is meters away. Reported as "I clicked it and it went all
-- the way under the map".
RM.editorClear()
terrainAt = function (x, y) return 0 end
ceilingAt = function (x, y) return nil end
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.editorAdd()
frame()
local atX, atY = gates()[1].x, gates()[1].y
-- The raycast is deliberately pointed somewhere useless: a drag follows the ray
-- across a plane at the gate's own height and never consults the raycast at all,
-- which is what makes woodland harmless.
aimAt(0, 0)
rayHit.pos = { x = 0, y = 120, z = 25 }   -- as if the ray had hit a treetop
mouse.clicked, mouse.down, mouse.released = true, true, false
frame()
mouse.clicked = false
check(gates()[1] and gates()[1].x == atX and gates()[1].y == atY,
  'a click leaves the gate exactly where it was')
check(routeState and routeState.nudgeSel ~= nil, 'but it IS picked')
-- Still held, and NOW the cursor has moved: that is a drag, and it moves BY the
-- travel rather than TO any hit point.
aimAt(0, 30)
frame()
check(gates()[1] and math.abs(gates()[1].y - (atY + 30)) < 1,
  'and the drag that follows moves it BY the cursor travel (y='
    .. tostring(gates()[1] and gates()[1].y) .. ')')
check(gates()[1] and gates()[1].z >= 0.49 and gates()[1].z < 5,
  'and does not take its height from the treetop the raycast hit (z='
    .. tostring(gates()[1] and gates()[1].z) .. ')')
letGo()

-- DOWN REFUSES GROUND IT CANNOT SEE. With no world under the gate at all, the
-- probe finds nothing -- and a drop with no floor under it is how a gate ends up
-- somewhere no control can reach.
RM.editorClear()
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.editorAdd()
frame()
clickAt(0, 0)
frame()
terrainAt = function (x, y) return -1e9 end   -- effectively no ground in range
local held = gates()[1] and gates()[1].z
RM.nudgeLift(-1)
RM.nudgeLift(-1)
check(gates()[1] and gates()[1].z == held,
  'Down does nothing when the ground cannot be found, rather than sinking (z='
    .. tostring(gates()[1] and gates()[1].z) .. ')')
terrainAt = function (x, y) return 0 end
RM.nudgeLift(-1)
check(gates()[1] and gates()[1].z >= 0.49, 'and works again once there is ground')
letGo()

-- ===========================================================================
-- A GENERATED GRID FOLLOWS THE TERRAIN
-- ===========================================================================
-- Reported alongside the checkpoint case: slots generated on uneven ground ended
-- up under the map. Every slot used to be handed the ANCHOR's z -- the height of
-- wherever the car generating the grid was standing -- which is a horizontal
-- plane laid through the hill. On a crest the rows behind the anchor are inside
-- the slope; in a dip they float above it.
RM.setNudgeMode(false)
RM.setEditorTarget('start')
RM.editorClear()

-- Ground that falls away behind the anchor: 1 in 10 down the -Y axis, which is
-- the direction a grid is laid back along.
terrainAt = function (x, y) return y * 0.1 end
veh.x, veh.y, veh.z = 0, 0, 0.5     -- anchor half a meter up, as a car sits
veh.hx, veh.hy = 0, 1               -- facing +Y, so the grid runs back down -Y
RM.generateStartPositions(6, 10, 4, 0, 2)
frame()

local slots = (routeState or {}).startPositions or {}
check(#slots == 6, 'six slots are generated (got ' .. #slots .. ')')

-- Row 0 is at the anchor, row 1 ten meters back, row 2 twenty. The ground there
-- is -1 and -2 meters, so a grid that ignored terrain would leave those rows one
-- and two meters in the air -- or buried, on ground that rises.
--
-- Measured over the FOOTPRINT. A slot is a level box 4.6 m long; on this slope
-- its front end is 0.23 m higher than its centre, and a slot half a meter over
-- its centre had that end in the hill. Reported as "the start positions go
-- under the map when the terrain changes angles".
--
-- A slot's z is the GROUND the car stands on (the car's own ref-node height is
-- added when it is placed). Reported as "floating above the track and it
-- damages some cars when it drops": every slot used to sit half a meter up.
local HL, HW = 2.3, 1.1   -- TUNE.START_SLOT_LEN / 2, TUNE.START_SLOT_WIDE / 2
local function footClear(sp)
  local fx, fy = sp.hx or 0, sp.hy or 1
  local rx, ry = fy, -fx
  local least, centre = math.huge, sp.z - terrainAt(sp.x, sp.y)
  for _, c in ipairs({ { 0, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
    local x = sp.x + fx * c[1] * HL + rx * c[2] * HW
    local y = sp.y + fy * c[1] * HL + ry * c[2] * HW
    least = math.min(least, sp.z - terrainAt(x, y))
  end
  return least, centre
end
local ok = true
for i, sp in ipairs(slots) do
  local least, centre = footClear(sp)
  if least < -0.01 or centre > 0.23 + 0.01 then
    ok = false
    print(string.format('    slot %d: z=%.2f least clearance=%.2f centre=%.2f',
      i, sp.z, least, centre))
  end
end
check(ok, 'no corner of any slot is under the ground, and none floats higher '
  .. 'than the slope makes it, rather than all sharing the anchor height')

-- A grid generated from a car up on a bridge stays on the deck, not the ground
-- under it: the probes start from the car.
RM.editorClear()
terrainAt = function (x, y) return 0 end
ceilingAt = function (x, y) return 19.6 end   -- the flyover's deck
veh.x, veh.y, veh.z = 0, 0, 20
RM.generateStartPositions(3, 10, 4, 0, 1)
frame()
slots = (routeState or {}).startPositions or {}
check(#slots == 3, 'three slots on the flyover')
check(slots[3] ~= nil and math.abs(slots[3].z - 19.6) < 0.01,
  'a grid generated up on a bridge stands on the deck, not the ground below it (z='
    .. tostring(slots[3] and slots[3].z) .. ')')
ceilingAt = function (x, y) return nil end

-- Every slot of the grid on screen, the worst one printed.
local function allClear(surfaceAt, label)
  local was = terrainAt
  if surfaceAt then terrainAt = surfaceAt end
  local good, list = true, (routeState or {}).startPositions or {}
  for i, sp in ipairs(list) do
    local least = footClear(sp)
    if least < -0.01 then
      good = false
      print(string.format('    %s slot %d: z=%.2f least clearance=%.2f', label, i, sp.z, least))
    end
  end
  terrainAt = was
  return good and #list > 0
end

-- A ROAD THAT BANKS across the grid: each slot's high side is above its centre.
RM.editorClear()
terrainAt = function (x, y) return x * 0.3 end
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.generateStartPositions(8, 10, 6, 0, 2)
frame()
check(allClear(nil, 'banked'), 'on a banking every corner of every slot clears the ground')

-- A ROAD THAT CLIMBS AWAY FROM POLE, on a deck 0.4 m over the terrain (a mesh
-- road). Probing from the anchor's height starts under the climb; the search
-- upward then met the terrain under the deck before the deck, and the slot went
-- under the road.
ceilingAt = function (x, y) return -y * 0.25 end
terrainAt = function (x, y) return -y * 0.25 - 0.4 end
RM.editorClear()
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.generateStartPositions(6, 11.4, 4, 0, 2)
frame()
check(allClear(ceilingAt, 'deck'),
  'on a climbing deck every slot clears the DECK, not the terrain under it')
ceilingAt = function (x, y) return nil end

-- THE SLIDERS re-lay the grid onto whatever the ground does there.
terrainAt = function (x, y) return x * 0.3 - y * 0.15 end
RM.editorClear()
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.generateStartPositions(8, 8, 6, 0, 2)
for _, s in ipairs({ { 14, 9, 4 }, { 22, 3, 1 }, { 5, 12, 3 } }) do
  RM.respaceGrid(s[1], s[2], s[3])
  frame()
  check(allClear(nil, 'respaced'), string.format(
    'respaced to %dm rows, %dm across, %d abreast: every slot still clears the ground',
    s[1], s[2], s[3]))
end

-- A SLOT TURNED ON A BANKING swings its long side across the slope.
RM.editorClear()
terrainAt = function (x, y) return x * 0.3 end
veh.x, veh.y, veh.z = 0, 0, 0.5
RM.editorAdd()
RM.setNudgeMode(true)
for _ = 1, 5 do frame() end
clickAt(0, 0)
letGo()
for _ = 1, 18 do mouse.wheel = 1; frame() end   -- a quarter turn
mouse.wheel = 0
check(allClear(nil, 'turned'), 'a slot turned across a banking is lifted clear of it')

-- DOWN AND UP on one slot. The ground changes under it, so it floats.
-- Reported: "we cant move them down", and each press of the panel's arrows
-- moved a slot the gate's two meters.
terrainAt = function (x, y) return y * 0.3 end
local function off()       -- the selected slot's height off its highest ground
  local sp = ((routeState or {}).startPositions or {})[1]
  return sp and (footClear(sp)) or math.huge
end
check(off() > 0.3, 'the slot floats once the ground under it drops (' .. off() .. ')')
RM.nudgeLift(-1)
check(math.abs(off()) < 0.01, 'one Down lands a floating slot on the ground (' .. off() .. ')')
RM.nudgeLift(-1)
check(math.abs(off() + 0.1) < 0.01,
  'the next goes a tenth of a meter under it, not two meters (' .. off() .. ')')
local hooksBefore = #hooks
for _ = 1, 30 do RM.nudgeLift(-1) end
check(math.abs(off() + 1.0) < 0.01, 'and no further than a meter under (' .. off() .. ')')
local msgs = 0
for k = hooksBefore + 1, #hooks do
  if hooks[k].event == 'RaceManagerEditorMsg' then msgs = msgs + 1 end
end
check(msgs > 0, 'a Down that cannot go further says so')
for _ = 1, 3 do RM.nudgeLift(1) end
check(math.abs(off() + 0.7) < 0.01, 'Up brings it back a tenth at a time (' .. off() .. ')')
for _ = 1, 30 do RM.nudgeLift(1) end
check(math.abs(off()) < 0.01, 'and stops on the ground: a slot never floats (' .. off() .. ')')
-- Shift+scroll is the same fine step.
mouse.shift = true
mouse.wheel = -1; frame(); mouse.wheel = 0
mouse.shift = false
check(math.abs(off() + 0.1) < 0.01, 'shift+scroll down is one tenth too (' .. off() .. ')')
-- HELD Down on a floating slot lands it and STAYS on the ground: going under
-- is a second, deliberate press.
for _ = 1, 3 do RM.nudgeLift(1) end
terrainAt = function (x, y) return y * 0.3 - 2 end   -- two meters of float
holdArrow(-1, 3)
check(math.abs(off()) < 0.01, 'a held Down lands a floating slot and stops on the ground ('
  .. off() .. ')')
hooksBefore = #hooks
holdArrow(-1, 3)
check(math.abs(off() + 1.0) < 0.01, 'held again, it goes under, to the meter limit (' .. off() .. ')')
msgs = 0
for k = hooksBefore + 1, #hooks do
  if hooks[k].event == 'RaceManagerEditorMsg' then msgs = msgs + 1 end
end
check(msgs == 1, 'and says why it stopped once, not every frame (' .. msgs .. ')')
holdArrow(1, 3)
check(math.abs(off()) < 0.01, 'held Up brings it back onto the ground and no higher (' .. off() .. ')')
RM.setNudgeMode(false)

-- ===========================================================================
-- WHERE A CAR LANDS ON A SLOT
-- ===========================================================================
-- The slot is the ground; the car's ref node (getPosition, setPositionRotation)
-- goes its own height over that, measured from its spawn box as stock
-- spawn.lua does, plus a tenth of a meter to drop.
RM.setEditorTarget('start')
RM.editorClear()
terrainAt = function (x, y) return 0 end
veh.x, veh.y, veh.z = 0, 0, 0.5
veh.hx, veh.hy = 0, 1
RM.editorAdd()
local function landsAt()
  RM.previewStartPosition(1)
  return veh.z
end
local sp1 = ((routeState or {}).startPositions or {})[1]
check(sp1 and math.abs(sp1.z) < 0.01, 'a slot added from a car is the ground, not the car (z='
  .. tostring(sp1 and sp1.z) .. ')')
-- A car 1.4 m tall whose ref node is 0.4 m over its lowest point.
veh.getDirectionVectorUp = function () return { x = 0, y = 0, z = 1 } end
veh.getSpawnWorldOOBB = function (self)
  local c = { x = self.x, y = self.y, z = self.z + 0.3 }
  return {
    getCenter = function () return c end,
    getHalfExtents = function () return { x = 1, y = 2.3, z = 0.7 } end,
  }
end
check(math.abs(landsAt() - 0.5) < 1e-6,
  'the car is placed its own ref height plus 0.1 over the slot (z=' .. veh.z .. ')')
-- A layout saved when slots floated: the car still lands on the ground.
terrainAt = function (x, y) return -0.5 end
check(math.abs(landsAt() - 0) < 1e-6,
  'a floating slot from an old layout drops the car from the ground, not the air (z='
    .. veh.z .. ')')
-- Lowered by hand: honored.
terrainAt = function (x, y) return 0.3 end
check(math.abs(landsAt() - 0.5) < 1e-6, 'a slot lowered by hand places the car lower (z='
  .. veh.z .. ')')
-- Buried by an old bug: no deeper than SLOT_SINK_MAX.
terrainAt = function (x, y) return 3 end
check(math.abs(landsAt() - 2.5) < 1e-6, 'a buried slot places the car at most a meter under (z='
  .. veh.z .. ')')
-- No measurable box: half a meter, the old fixed lift.
veh.getSpawnWorldOOBB = function () return nil end
terrainAt = function (x, y) return 0 end
check(math.abs(landsAt() - 0.6) < 1e-6, 'an unmeasured car falls back to half a meter (z='
  .. veh.z .. ')')
veh.getDirectionVectorUp = nil
RM.editorClear()

-- ===========================================================================
-- PICKING SEVERAL GRID SLOTS AND MOVING THEM AS ONE
-- ===========================================================================
-- Ticks in the panel or shift+click in Place mode pick slots; whatever Place
-- mode then does to one picked slot it does to all of them, as one block.
do
  local function settle() for _ = 1, 5 do frame() end end
  local function list() return (routeState or {}).startPositions or {} end
  local function picks() return table.concat((routeState or {}).gridPicked or {}, ',') end
  local function shiftClickAt(x, y)
    aimAt(x, y)
    mouse.shift = true
    mouse.clicked, mouse.down, mouse.released = true, true, false
    frame()
    mouse.clicked, mouse.shift = false, false
    letGo()
  end
  local function xy(i) local s = list()[i]; return s and s.x, s and s.y end
  local function near(a, b) return a and b and math.abs(a - b) < 0.01 end
  local function dist(i, j)
    local a, b = list()[i], list()[j]
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
  end

  terrainAt = function (x, y) return 0 end
  ceilingAt = function (x, y) return nil end
  RM.setEditorTarget('start')
  RM.editorClear()
  -- (-2, 0) (2, 0) / (-2, -10) (2, -10) / (-2, -20) (2, -20), all facing +Y.
  veh.x, veh.y, veh.z = 0, 0, 0.5
  RM.generateStartPositions(6, 10, 4, 0, 2)
  frame()
  check(#list() == 6, 'six slots to pick from')
  check(picks() == '', 'nothing is picked to begin with')

  -- THE PANEL'S TICKS
  RM.pickStartPosition(1)
  RM.pickStartPosition(3)
  check(picks() == '1,3', 'ticking P1 and P3 picks both (got ' .. picks() .. ')')
  RM.pickStartPosition(3)
  check(picks() == '1', 'ticking P3 again unpicks it')
  RM.pickAllStartPositions(true)
  check(picks() == '1,2,3,4,5,6', 'All picks every slot')
  RM.pickAllStartPositions(false)
  check(picks() == '', 'None clears them')

  -- PLACE MODE: a click picks one, shift+click adds
  RM.setNudgeMode(true)
  settle()
  clickAt(-2, 0)
  letGo()
  check(picks() == '1', 'a click in Place mode picks that slot alone')
  shiftClickAt(2, 0)
  shiftClickAt(-2, -10)
  check(picks() == '1,2,3', 'shift+click adds slots to it (got ' .. picks() .. ')')

  -- A DRAG ON ANY PICKED SLOT MOVES THEM ALL, by the same amount
  local x4, y4 = xy(4)
  clickAt(2, 0)
  dragTo(12, 5)
  letGo()
  local x1, y1 = xy(1)
  local x2, y2 = xy(2)
  local x3, y3 = xy(3)
  check(near(x1, 8) and near(y1, 5) and near(x2, 12) and near(y2, 5)
        and near(x3, 8) and near(y3, -5),
    'dragging P2 carries P1 and P3 with it, keeping the block\'s shape')
  local nx4, ny4 = xy(4)
  check(nx4 == x4 and ny4 == y4, 'and leaves the unpicked slots where they were')
  check(picks() == '1,2,3', 'and the picks survive the drag')
  check((routeState or {}).gridGenerated == false,
    'a moved block is hand-placed now: the sliders let go of it')

  -- SHIFT+CLICK A PICKED SLOT TAKES IT OUT
  shiftClickAt(8, -5)
  check(picks() == '1,2', 'shift+click on a picked slot unpicks it')

  -- A PLAIN CLICK OUTSIDE THE GROUP starts a new one
  clickAt(2, -10)
  letGo()
  check(picks() == '4', 'a plain click on an unpicked slot picks it alone')

  -- SCROLL TURNS THE GROUP AS A BLOCK about its centre
  shiftClickAt(8, 5)
  shiftClickAt(12, 5)
  check(picks() == '1,2,4', 'three picked to turn')
  local d12, d14 = dist(1, 2), dist(1, 4)
  clickAt(8, 5)
  letGo()
  for _ = 1, 18 do mouse.wheel = 1; frame() end   -- a quarter turn
  mouse.wheel = 0
  check(math.abs(dist(1, 2) - d12) < 0.01 and math.abs(dist(1, 4) - d14) < 0.01,
    'turning keeps the gaps between the picked slots')
  local h = list()[2]
  check(h and math.abs(h.hx + 1) < 1e-6 and math.abs(h.hy) < 1e-6,
    'and turns each heading with the block (P2 now faces -X)')
  check(near(list()[1].x, list()[2].x),
    'P1 and P2, side by side before, are now one behind the other')

  -- UP AND DOWN MOVE THE WHOLE GROUP
  local z1, z2, z5 = list()[1].z, list()[2].z, list()[5].z
  for _ = 1, 3 do RM.nudgeLift(-1) end
  check(math.abs(list()[1].z - (z1 - 0.3)) < 0.01 and math.abs(list()[2].z - (z2 - 0.3)) < 0.01,
    'Down lowers every picked slot')
  check(list()[5].z == z5, 'and no other')
  for _ = 1, 5 do RM.nudgeLift(1) end
  check(math.abs(list()[1].z - z1) < 0.01 and math.abs(list()[2].z - z2) < 0.01
    and allClear(nil, 'group up'), 'Up brings each of them back onto its own ground')
  settle()

  -- DELETE REMOVES THE GROUP
  RM.nudgeDelete()
  settle()
  check(#list() == 3, 'Delete removes all three picked slots (left ' .. #list() .. ')')
  check(picks() == '', 'and nothing is picked afterwards')
  RM.setNudgeMode(false)

  -- PICKS FOLLOW THE SLOT through a reorder and the sliders
  RM.editorClear()
  veh.x, veh.y, veh.z = 0, 0, 0.5
  RM.generateStartPositions(6, 10, 4, 0, 2)
  RM.pickStartPosition(2)
  RM.pickStartPosition(5)
  RM.respaceGrid(14, 6, 2)
  check(picks() == '2,5', 'respacing keeps the picks on the same slots (got ' .. picks() .. ')')
  RM.reorderCheckpoint(2, 1)
  check(picks() == '1,5', 'moving a picked slot up the order takes its pick with it')

  -- MOVE PICKED HERE: the block lands with its first slot on the car, turned
  -- to face the way the car faces.
  local realDir = veh.getDirectionVector
  veh.getDirectionVector = function () return { x = 1, y = 0, z = 0 } end
  local gap = dist(1, 5)
  local ux, uy = xy(2)
  veh.x, veh.y, veh.z = 500, 500, 0.5
  RM.movePickedStartPositions()
  local lead = list()[1]
  check(lead and near(lead.x, 500) and near(lead.y, 500),
    'the first picked slot lands where the car is')
  check(lead and math.abs(lead.hx - 1) < 1e-6 and math.abs(lead.hy) < 1e-6,
    'facing the way the car faces')
  check(math.abs(dist(1, 5) - gap) < 0.01, 'and the rest keep their place in the block')
  local vx, vy = xy(2)
  check(vx == ux and vy == uy, 'and an unpicked slot stays where it was')
  veh.getDirectionVector = realDir

  -- A BLOCK DRAGGED OVER A CREST rides it and comes back down.
  terrainAt = function (x, y) return math.max(0, 3 - math.abs(y - 530) * 0.3) end
  RM.pickAllStartPositions(true)
  RM.setNudgeMode(true)
  settle()
  local sx, sy = list()[1].x, list()[1].y
  clickAt(sx, sy)
  for k = 1, 30 do dragTo(sx, sy + k) end
  check(allClear(nil, 'on crest'), 'a block dragged onto a crest keeps every slot out of it')
  for k = 29, 0, -1 do dragTo(sx, sy + k) end
  letGo()
  local floating = false
  for _, sp in ipairs(list()) do
    if sp.z - terrainAt(sp.x, sp.y) > 0.75 then floating = true end
  end
  check(not floating and allClear(nil, 'off crest'),
    'and dragged back off it, settles to the ground again rather than floating')
  RM.setNudgeMode(false)
  RM.pickAllStartPositions(false)
  RM.editorClear()
  terrainAt = function (x, y) return 0 end
end

-- ===========================================================================
-- PLACE MODE ON THE ARENA: the same mouse, the derby's lists
-- ===========================================================================
-- The derby editor used to place everything by driving to the spot and pressing
-- a button, which is a lap of the perimeter per correction. Place mode is the
-- race editor's mouse editing pointed at the arena instead -- one
-- implementation, one set of gestures.
--
-- What is different, and what these cases are really about: THE SERVER OWNS THE
-- ARENA. A track gate is this client's own and is edited in place; a marker is
-- a request. So nothing here may edit the local copy and call it done, and
-- nothing may send a request per frame of a drag either -- that would be a
-- broadcast to the whole lobby per frame to describe a marker being slid a few
-- meters.
do
  local function sentOf(event)
    local out = {}
    for _, m in ipairs(sent) do
      if m.event == event then out[#out + 1] = m.payload end
    end
    return out
  end

  -- An arena with three markers and one start position, as the server would
  -- have broadcast it. Placed well away from the race gates so a pick can never
  -- be ambiguous between the two editors.
  local function arena()
    handlers['RM_DerbyUpdate']({
      rmProtocol = 2, derbyPhase = 'idle', derbyPlayers = {},
      boundaryMode = 'polygon',
      boundary = { { x = 500, y = 0, z = 0 }, { x = 600, y = 0, z = 0 },
                   { x = 600, y = 100, z = 0 } },
      startPositions = { { x = 550, y = 50, z = 0, hx = 0, hy = 1 } },
    })
  end
  arena()
  RM.setDerbyEditorOpen(true)
  RM.setNudgeMode(true)
  -- Burn any UI grace the track-editor cases above left armed: a button press
  -- there suppresses the next few world clicks, which is the whole point of it.
  for _ = 1, 10 do frame() end
  -- The same module instance the extension holds: require caches, so this is
  -- the live arena rather than a second copy of it.
  local DB = require('raceManager/derby')
  -- EVERY PANEL BUTTON ARMS A GRACE that swallows the next few world clicks,
  -- because the panel is a CEF overlay and a press on it arrives here as a
  -- world click too. So a case that presses a button and then clicks the world
  -- has to let that grace expire, exactly as a human does by not moving the
  -- mouse and clicking within three frames.
  local function afterButton() for _ = 1, 10 do frame() end end

  -- THE TARGET DECIDES WHICH LIST. Both editors are open and both have points
  -- in the world; only the selected target may be picked out of.
  RM.setEditorTarget('derbyMarker')
  sent = {}
  clickAt(600, 0)
  check((routeState or {}).nudgeSel == 2,
    'a click picks the arena marker under it, not a checkpoint on another tab')

  -- A DRAG SENDS NOTHING UNTIL IT IS LET GO OF.
  dragTo(620, 10)
  dragTo(640, 20)
  check(#sentOf('RM_DerbyMoveMarker') == 0,
    'a drag in progress sends nothing: one request per frame would be a lobby '
      .. 'broadcast per frame to describe a marker being slid')
  letGo()
  local moves = sentOf('RM_DerbyMoveMarker')
  check(#moves == 1, 'and exactly one request when the mouse is released')
  check(moves[1] and moves[1].index == 2,
    'naming the marker that moved')
  check(moves[1] and math.abs(moves[1].x - 640) < 25,
    'and where it ended up, not where it started')

  -- CTRL+CLICK ASKS FOR A NEW ONE, and adds nothing locally: the index of a
  -- marker that does not exist yet is not knowable until the broadcast.
  sent = {}
  local before = #DB.derbyState.boundary
  ctrlClickAt(700, 200)
  check(#sentOf('RM_DerbyAddMarker') == 1, 'ctrl+click asks the server for a new marker')
  check(#DB.derbyState.boundary == before,
    'and nothing appears locally until the server says so: the arena on screen '
      .. 'is always what the server actually holds')

  -- DELETE IS A REQUEST TOO.
  sent = {}
  clickAt(500, 0)
  RM.nudgeDelete()
  local del = sentOf('RM_DerbyRemoveMarker')
  check(#del == 1 and del[1].index == 1, 'delete asks the server, by index')
  afterButton()

  -- START POSITIONS ARE THE OTHER LIST, and they carry a facing.
  RM.setEditorTarget('derbyStart')
  sent = {}
  clickAt(550, 50)
  check((routeState or {}).nudgeSel == 1, 'the start position is picked on its own tab')
  RM.nudgeTurn(1)
  local turns = sentOf('RM_DerbyMoveStart')
  check(#turns == 1, 'turning one sends it straight away rather than waiting for a release')
  check(turns[1] and turns[1].hx ~= nil and turns[1].hy ~= nil,
    'and carries the heading, which is the thing that was changed')
  afterButton()

  -- A HELD ARROW IS A DRAG for the server's purposes: one request, on release.
  sent = {}
  RM.nudgeLiftHold(1)
  heldFrames(1, 90)
  check(#sentOf('RM_DerbyMoveStart') == 0, 'a held arrow sends nothing while held')
  RM.nudgeLiftHold(0)
  local lifts = sentOf('RM_DerbyMoveStart')
  check(#lifts == 1 and lifts[1].z > 0.5,
    'and one request on release, with where it ended up (z=' .. tostring(lifts[1] and lifts[1].z) .. ')')
  afterButton()

  -- THE RECTANGLE'S CENTER. One point standing for the whole arena: dragging it
  -- moves the rectangle and must not touch its extents or its rotation.
  handlers['RM_DerbyUpdate']({
    rmProtocol = 2, derbyPhase = 'idle', derbyPlayers = {},
    boundaryMode = 'rect',
    shape = { cx = 800, cy = 0, cz = 0, halfW = 50, halfL = 40, rot = 0.3 },
    boundary = { { x = 750, y = -40, z = 0 }, { x = 850, y = -40, z = 0 },
                 { x = 850, y = 40, z = 0 }, { x = 750, y = 40, z = 0 } },
    startPositions = {},
  })
  RM.setEditorTarget('derbyCenter')
  sent = {}
  clickAt(800, 0)
  check((routeState or {}).nudgeSel == 1, 'the arena center picks as a list of one')
  dragTo(830, 30)
  letGo()
  local shapes = sentOf('RM_DerbySetShape')
  check(#shapes == 1, 'dragging the center sends one shape request')
  check(shapes[1] and shapes[1].cx ~= nil and shapes[1].cy ~= nil,
    'carrying the new center')
  check(shapes[1] and shapes[1].halfW == nil and shapes[1].halfL == nil
        and shapes[1].rot == nil,
    'and NOTHING else: the server keeps what it is not sent, so naming only the '
      .. 'center is what stops a drag resizing or turning the arena')

  -- A rectangle's corners are derived from the center and rebuilt on every
  -- change, so dragging one would be undone by the next broadcast. The marker
  -- target simply has no list in that mode.
  RM.setEditorTarget('derbyMarker')
  sent = {}
  clickAt(750, -40)
  check((routeState or {}).nudgeSel == nil,
    'rectangle corners are not draggable: they are derived from the center, '
      .. 'and the center is the handle')

  RM.setNudgeMode(false)
  RM.setDerbyEditorOpen(false)
  RM.setEditorTarget('main')
end

if fails == 0 then
  print('nudge_test: ' .. checks .. ' checks, 0 failures')
else
  print('nudge_test: ' .. fails .. ' FAILURES of ' .. checks .. ' checks')
  os.exit(1)
end
