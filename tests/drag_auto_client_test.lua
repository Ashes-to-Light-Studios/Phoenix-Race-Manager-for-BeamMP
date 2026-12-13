-- Headless test for the drag strip in lua/ge/extensions/raceManager.lua and
-- its drag.lua:
--   * AUTO PRACTICE on a strip: no button and no teleport. Pull up to a lane,
--     creep into the beams, sit still, and the tree drops; the pass is timed
--     for this driver alone. The next arms once the car has left the lanes.
--     It stops for a pass on the strip and while the car is on the drag grid.
--   * Placement with repair off moves the car without a reset (the cluster
--     move), so damage and fuel stay. Refuel on fills the tanks after it.
--     Repair on with refuel off reads the tanks first and puts them back.
--   * The drag grid holds the car; its pass call lets go of that hold.
--   * No resets while a ladder is live and this driver is still in it, stood
--     down or not: the keys are filtered, and a reset past the filter is undone.
-- Run from the repo root: lua5.3 tests/drag_auto_client_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local sent     = {}
local hooks    = {}
local handlers = {}
local cmds     = {}   -- every queueLuaCommand on our car
local resets   = 0    -- setPositionRotation: a reset, repaired and refuelled
local moves    = {}   -- setClusterPosRelRot: a move that is not a reset
local filter   = {}   -- input filter group -> blocked

-- Just enough quaternion for the cluster move (inverse and product).
local Q = {}
Q.__index = Q
local function mkq(x, y, z, w) return setmetatable({ x = x, y = y, z = z, w = w }, Q) end
function Q:inversed() return mkq(-self.x, -self.y, -self.z, self.w) end
function Q.__mul(a, b)
  return mkq(a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
             a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
             a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
             a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
end

local veh = { id = 7, x = 0, y = 0, z = 0, hx = 0, hy = 1 }
function veh:getID() return self.id end
function veh:getPosition() return { x = self.x, y = self.y, z = self.z } end
function veh:getRotation() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:getDirectionVector() return { x = self.hx, y = self.hy, z = 0 } end
function veh:getVelocity() return { x = 0, y = 0, z = 0 } end
function veh:getJBeamFilename() return 'etk800' end
function veh:setPositionRotation(x, y, z)
  resets = resets + 1
  self.x, self.y, self.z = x, y, z
end
function veh:getRefNodeId() return 0 end
function veh:getClusterRotationSlow() return { x = 0, y = 0, z = 0, w = 1 } end
function veh:setClusterPosRelRot(_, x, y, z)
  moves[#moves + 1] = { x = x, y = y, z = z }
  self.x, self.y, self.z = x, y, z
end
function veh:applyClusterVelocityScaleAdd() end
function veh:setOriginalTransform() end
function veh:queueLuaCommand(c) cmds[#cmds + 1] = c end
function veh:setMeshAlpha() end

be               = { getPlayerVehicle = function () return veh end }
getPlayerVehicle = function (_) return veh end
getAllVehicles   = function () return { veh } end
beamng_version   = '0.39.0.0'

vec3 = function (x, y, z) return { x = x, y = y, z = z } end
quat = function (x, y, z, w)
  if type(x) == 'table' then return mkq(x.x, x.y, x.z, x.w) end
  return mkq(x, y, z, w)
end
log  = function () end
guihooks = { trigger = function (e, p) hooks[#hooks + 1] = { event = e, payload = p } end }

MPGameNetwork      = {}
MPConfig           = { getPlayerServerID = function () return 1 end }
TriggerServerEvent = function (e, p) sent[#sent + 1] = { event = e, payload = p } end
AddEventHandler    = function (e, fn) handlers[e] = fn end
jsonEncode = function (t) return t end
jsonDecode = function (v) return v end
math.atan2 = math.atan2 or function (y, x) return math.atan(y, x) end

core_input_actionFilter = { setGroup = function () end,
                            addAction = function (_, group, on) filter[group] = on end }
core_vehicle_partmgmt   = { getConfig = function ()
  return { parts = {}, vars = {}, configName = 'Stock' }
end }

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local RM = dofile('lua/ge/extensions/raceManager.lua')
RM.onExtensionLoaded()

local function frame(n)
  for _ = 1, (n or 1) do RM.onUpdate(0.05) end
end
local function at(x, y, hy)
  veh.x, veh.y, veh.z = x, y, 0
  veh.hx, veh.hy = 0, hy or 1
  frame()
end
local function burn(seconds) frame(math.floor(seconds / 0.05 + 0.5)) end
local function lastHook(name)
  for i = #hooks, 1, -1 do
    if hooks[i].event == name then return hooks[i].payload end
  end
end
local function route() return lastHook('RaceManagerRoute') or {} end
local function sentCount(event)
  local n = 0
  for _, s in ipairs(sent) do if s.event == event then n = n + 1 end end
  return n
end
local function cmdWith(text)
  for _, c in ipairs(cmds) do
    if c:find(text, 1, true) then return c end
  end
end
local function dragState(t)
  t.rmProtocol = 2
  handlers['RM_DragUpdate'](t)
end

-- Two lanes side by side on y = 0, facing +y; the drag grid ten metres back.
-- Start gate at y = 20, the finish at y = 400.
handlers['RM_ReleaseSpectate']({ source = 'race' })
handlers['RM_ApplyLayout']({
  name = 'strip', width = 40, height = 10, depth = 2,
  pointToPoint = true, drag = true,
  checkpoints = {
    { x = 2, y = 20, z = 0, hx = 0, hy = 1 },
    { x = 2, y = 400, z = 0, hx = 0, hy = 1 },
  },
  startPositions = {
    { x = 0, y = 0, z = 0, hx = 0, hy = 1 }, { x = 4, y = 0, z = 0, hx = 0, hy = 1 },
    { x = 0, y = -10, z = 0, hx = 0, hy = 1 }, { x = 4, y = -10, z = 0, hx = 0, hy = 1 },
  },
})
dragState({ dragPhase = 'idle', lanes = 2, tree = 'sportsman', stageMode = 'rollup',
            timeout = 60, repair = true, refuel = true })
at(40, -60)
frame(40)   -- the release above queued a placement ghost: let it settle
handlers['RM_Update']({ rmProtocol = 2, phase = 'waiting', totalLaps = 3, maxResets = -1,
                        drivers = {}, layoutName = '', autoPracticeNow = true })
frame(3)

-- ---------------------------------------------------------------------------
print('--- auto practice on a strip: no button, no teleport ---')
-- ---------------------------------------------------------------------------
check(route().practice == true and route().practiceAuto == true and route().practiceDrag == true,
  'between sessions a drag strip runs auto practice')
check(resets == 0 and #moves == 0 and veh.x == 40 and veh.y == -60, 'and the car is not moved')
hooks = {}
at(4, -5)
local tree = lastHook('RaceManagerDragTree')
check(tree and tree.lane == 2 and tree.rollup == true, 'pulling up behind lane 2 puts the car in it')
at(4, -0.2)
tree = lastHook('RaceManagerDragTree')
check(tree and tree.staged == true and tree.prestaged == true, 'creeping into the beams stages it')
check(sentCount('RM_DragStaged') == 0, 'and tells the server nothing')
-- The settle (1.2 s), the pre-roll (up to 2.5 s) and the lights (1.5 s).
for _ = 1, 120 do
  if lastHook('RaceManagerDragTree').stage == 'green' then break end
  frame()
end
check(lastHook('RaceManagerDragTree').stage == 'green', 'sitting still drops the tree, to the green')
at(4, 2)
at(4, 395)
at(4, 405)
local run = lastHook('RaceManagerDragRun')
check(run and run.practice == true and type(run.et) == 'number' and run.foul ~= true,
  'the pass is timed, as practice')
check(sentCount('RM_DragResult') == 0, 'and reported to nobody')
check(resets == 0 and #moves == 0, 'nothing teleported the car')

-- ---------------------------------------------------------------------------
print('--- the next pass arms from the lanes, facing down them ---')
-- ---------------------------------------------------------------------------
hooks = {}
at(0, -5, -1)
check(lastHook('RaceManagerDragTree') == nil, 'a car facing back up the strip is in no lane')
at(0, -5, 1)
tree = lastHook('RaceManagerDragTree')
check(tree and tree.lane == 1, 'turned round behind lane 1, it is in lane 1')
hooks = {}
at(30, -5, 1)
tree = lastHook('RaceManagerDragTree')
check(tree and tree.stage == 'off', 'driving away takes the lights down')
hooks = {}
at(0, -10, 1)
check(lastHook('RaceManagerDragTree') == nil, 'a car on grid spot 3 is in no lane')

-- ---------------------------------------------------------------------------
print('--- a pass on the strip, and the drag grid, stop it ---')
-- ---------------------------------------------------------------------------
dragState({ dragPhase = 'staging', lanes = 2 })
frame(2)
check(route().practice ~= true, 'a pass on the strip stops auto practice')
dragState({ dragPhase = 'ready', lanes = 2 })
frame(2)
check(route().practice == true and route().practiceAuto == true, 'between passes it is back')

cmds, moves = {}, {}
local before = resets
handlers['RM_DragLane']({ lineup = true, slot = 3, hold = true, order = 1, count = 1,
                          vs = 'Driver9', repair = false, refuel = false })
frame(3)
check(route().practice ~= true, 'a car on the drag grid does not auto practice')
check(#moves == 1 and moves[1].y == -10 and moves[1].x == 0,
  'repair off: put on grid spot 3 by a move that is not a reset')
check(resets == before, 'and never reset')
check(cmdWith('controller.setFreeze(1)') ~= nil, 'and held there')
check(cmdWith('= true, {}') == nil, 'refuel off: the tanks are not touched')
frame(40)
check(route().practice ~= true, 'still held on the grid after the placement settles')

-- ---------------------------------------------------------------------------
print('--- the pass call lets go of the grid; refuel off puts the fuel back ---')
-- ---------------------------------------------------------------------------
cmds, moves = {}, {}
before = resets
handlers['RM_DragLane']({ lane = 1, slot = 1, count = 1, order = 1, rollup = true, back = 5,
                          prestageAt = -1.2, stageAt = -0.35, stagePast = 2.0,
                          repair = true, refuel = false })
check(cmdWith('controller.setFreeze(0)') ~= nil, 'the grid hold comes off first')
check(cmdWith('= false, {}') ~= nil, 'repair on, refuel off: the tanks are read before the reset')
frame(4)
check(resets == before, 'and the placement waits for that read')
RM.onPitRead(7, { { 'mainTank', 0.4, 60 } }, 0, 0, {}, {})
frame(2)
check(resets == before + 1 and math.abs(veh.y + 5) < 1e-6,
  'then the car is reset onto the roll-up spot, five metres short of lane 1')
local fill = cmdWith('setRemainingRatio(rmR)')
check(fill ~= nil and fill:find('["mainTank"]=0.400000', 1, true) ~= nil,
  'and the fuel it had goes back in')
dragState({ dragPhase = 'idle', lanes = 2 })
frame(40)

-- ---------------------------------------------------------------------------
print('--- repair off, refuel on: moved, then filled ---')
-- ---------------------------------------------------------------------------
cmds, moves = {}, {}
before = resets
handlers['RM_DragLane']({ lane = 2, slot = 2, count = 1, order = 1, hold = true,
                          repair = false, refuel = true })
frame(3)
check(#moves == 1 and moves[1].x == 4 and resets == before, 'placed on lane 2 without a reset')
check(cmdWith('= true, {}') ~= nil, 'and the tanks filled')
handlers['RM_DragAborted']({ reason = 'waved off' })
frame(40)

-- ---------------------------------------------------------------------------
print('--- no resets while the ladder is live and we are in it ---')
-- ---------------------------------------------------------------------------
local function ladder(phase, status)
  dragState({ dragPhase = phase, lanes = 2, repair = false, refuel = false, entrants = {
    { id = 1, seed = 1, name = 'Me', status = status },
    { id = 2, seed = 2, name = 'Driver9', status = 'in' },
  } })
  frame(2)
end
local function notice(text)
  for i = #hooks, 1, -1 do
    local h = hooks[i]
    if h.event == 'RaceManagerNotice' and h.payload.msg:find(text, 1, true) then return h.payload end
  end
end
-- A reset that got past the filter (the Pause menu's): the car is somewhere
-- else and the hook fires.
local function slippedReset(x, y)
  veh.x, veh.y = x, y
  RM.onVehicleResetted(7)
  frame()
end

-- The last section's lane, held, in an idle phase: let it go.
handlers['RM_DragLane']({ release = true })
frame(40)
check(filter.raceManagerResets ~= true, 'before the ladder the reset keys work')
hooks = {}
ladder('ready', 'in')
check(filter.raceManagerResets == true, 'a live ladder with us in it filters the reset keys off')
check(notice('No resets in the drag ladder') ~= nil, 'and says so')
hooks = {}
ladder('ready', 'in')
check(notice('No resets in the drag ladder') == nil, 'once, not on every broadcast')

at(20, -30)
frame(10)
before = resets
hooks = {}
slippedReset(60, 60)
check(veh.x == 20 and veh.y == -30 and resets == before + 1, 'a reset past the filter is undone')
check(notice('RESET BLOCKED') ~= nil, 'and refused out loud')

handlers['RM_ForceSpectate']({ source = 'drag', reason = 'Pass on the strip' })
frame(10)
check(filter.raceManagerResets == true, 'stood down for a pass: still no resets')
burn(1.2)
slippedReset(70, 70)
check(veh.x == 20 and veh.y == -30, 'and one past the filter is undone')
handlers['RM_ReleaseSpectate']({ source = 'drag' })
frame(40)

dragState({ dragPhase = 'staging', lanes = 2 })
frame(2)
check(filter.raceManagerResets == true, 'the pass broadcast carries no rows: still in the ladder')

ladder('ready', 'out')
check(filter.raceManagerResets == false, 'knocked out: the reset keys are back')
burn(1.2)
slippedReset(80, 80)
check(veh.x == 80 and veh.y == 80, 'and a reset is left alone')

ladder('ready', 'in')
check(filter.raceManagerResets == true, 'back in: blocked again')
ladder('complete', 'champion')
check(filter.raceManagerResets == false, 'the ladder complete: the reset keys are back')
dragState({ dragPhase = 'idle', lanes = 2, entrants = {} })
frame(2)
check(filter.raceManagerResets == false, 'and with no ladder at all')

print(string.format('\n%d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
