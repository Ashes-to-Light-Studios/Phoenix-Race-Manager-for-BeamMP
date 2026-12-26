-- Headless test for THE TRACK EDITOR'S ACTIONS on the client: placing, moving,
-- undoing and renumbering, and what is refused. Place mode's mouse is
-- tests/nudge_test.lua, whose track it is tests/editor_buffer_test.lua.
--
-- Run from the repo root: lua5.3 tests/editor_actions_test.lua

local check, done = dofile('tests/lib/check.lua')('editor_actions_test')
local car = dofile('tests/lib/client.lua')
local RM, veh = car.RM, car.veh
local NET = MPGameNetwork

local function route() RM.setEditorOpen(true); RM.setShowPoles(true); RM.editorToggleVisualize()
  local r = car.hooks[#car.hooks].payload; RM.editorToggleVisualize(); return r end
local function told()
  for i = #car.hooks, 1, -1 do
    if car.hooks[i].event == 'RaceManagerEditorMsg' then return car.hooks[i].payload.msg end
  end
end
local function put(x, y, hx, hy) veh.x, veh.y, veh.hx, veh.hy = x, y, hx or 0, hy or 1 end
local function near(a, b) return type(a) == 'number' and math.abs(a - b) < 1e-6 end
-- Gates as their y, in order: '10 20 30'.
local function ys(list)
  local out = {}
  for i, g in ipairs(list) do out[i] = string.format('%d', g.y) end
  return table.concat(out, ' ')
end
-- Branch gates as 'slot@x'.
local function slots(list)
  local out = {}
  for i, g in ipairs(list) do out[i] = string.format('%d@%d', g.slot, g.x) end
  return table.concat(out, ' ')
end
-- A route with gates at y = 10, 20 ... and branch gates at x = 1, 2 ... on `at`.
local function build(n, at)
  RM.setEditorTarget('branch'); RM.editorClear()
  RM.setEditorTarget('main'); RM.editorClear()
  for i = 1, n do put(0, i * 10); RM.editorAdd() end
  for i, slot in ipairs(at or {}) do
    RM.setEditorTarget('branch'); RM.setBranchSlot(slot)
    put(i, slot * 10); RM.editorAdd()
  end
  RM.setEditorTarget('main')
end
local function carless(fn)
  local realBe, realPlayer, realAll = be, getPlayerVehicle, getAllVehicles
  be, getPlayerVehicle = { getPlayerVehicle = function () end }, function () end
  getAllVehicles = function () return {} end
  car.hooks = {}
  fn()
  be, getPlayerVehicle, getAllVehicles = realBe, realPlayer, realAll
end

-- ---------------------------------------------------------------------------
-- 1. What kind of track it is
-- ---------------------------------------------------------------------------
car.sent = {}
RM.setPointToPoint(true, true)
check(route().pointToPoint == true and route().dragStrip == true, 'a drag strip is a sprint')
local said
for _, m in ipairs(car.sent) do if m.event == 'RM_SetPointToPoint' then said = m.payload end end
check(said and said.enabled == true and said.drag == true, 'and the server is told')
RM.setPointToPoint(false, true)
check(route().pointToPoint == false and route().dragStrip == false, 'a circuit is never a drag strip')
MPGameNetwork = nil
car.sent = {}
RM.setPointToPoint(true)
check(route().pointToPoint == true and #car.sent == 0, 'offline it is only this PC\'s')
RM.setPointToPoint(false)
MPGameNetwork = NET

-- ---------------------------------------------------------------------------
-- 2. Main gates
-- ---------------------------------------------------------------------------
build(3)
check(ys(route().waypoints) == '10 20 30', 'three gates placed at the car')
RM.editorUndo()
check(ys(route().waypoints) == '10 20', 'undo takes the last one')
put(5, 15); RM.insertCheckpoint(2)
check(ys(route().waypoints) == '10 15 20', 'insert puts one before')
put(7, 16, 1, 0); RM.moveCheckpoint(2)
local g = route().waypoints[2]
check(g.x == 7 and g.y == 16 and g.hx == 1 and g.width ~= nil, 'move takes it to the car, its size kept')
RM.moveCheckpoint(9); RM.removeCheckpoint(9); RM.setCheckpointOverride(9, 5, 5)
check(ys(route().waypoints) == '10 16 20', 'a gate that is not there is left alone')
RM.previewCheckpoint(3)
check(near(veh.y, 20) and near(veh.x, 0), 'preview stands the car on the gate')
RM.setCheckpointWidth(33); RM.setCheckpointHeight(12); RM.setCheckpointDepth(3)
check(route().width == 33 and route().height == 12 and route().depth == 3, 'the size of the next gate')
RM.setCheckpointOverride(1, 44, 0, 0)
g = route().waypoints[1]
check(g.width == 44 and g.height == nil and g.depth ~= nil, 'one gate\'s own size: 0 is the default, but not for depth')

-- ---------------------------------------------------------------------------
-- 3. Branch gates follow the checkpoint they are on
-- ---------------------------------------------------------------------------
build(4, { 1, 2, 4 })
check(slots(route().branches) == '1@1 2@2 4@3', 'three branch gates on checkpoints 1, 2 and 4')
RM.setFirstCheckpoint(3); RM.setPitFirstCheckpoint(4)
put(0, 5); RM.insertCheckpoint(2)
check(slots(route().branches) == '1@1 3@2 5@3', 'a checkpoint put in moves the ones after it up')
check(route().firstCheckpoint == 4 and route().pitFirstCheckpoint == 5, 'and the out laps\' first checkpoints')
RM.removeCheckpoint(2)
check(slots(route().branches) == '1@1 2@2 4@3' and route().firstCheckpoint == 3, 'and taking it out moves them back')
RM.reorderCheckpoint(4, 1)
check(ys(route().waypoints) == '40 10 20 30' and slots(route().branches) == '2@1 3@2 1@3', 'reordered, each stays with its own')
check(route().firstCheckpoint == 4 and route().pitFirstCheckpoint == 1, 'and so do the out laps')
car.hooks = {}
RM.removeCheckpoint(2)
check(slots(route().branches) == '2@2 1@3' and told() == 'Checkpoint 2 removed: 1 branch gate(s) on that slot dropped with it',
  'a checkpoint taken out takes its branch gates, and says so')
RM.setBranchGateSlot(1, 3)
check(slots(route().branches) == '3@2 1@3', 'a branch gate moved to another checkpoint')
RM.setBranchGateSlot(1, 99); check(route().branches[1].slot == 3, 'no further than the last')
RM.setBranchGateSlot(1, -4); check(route().branches[1].slot == 1, 'nor below the first')
RM.setBranchGateSlot(9, 1); RM.removeBranchGate(9)
RM.removeBranchGate(1)
check(slots(route().branches) == '1@3', 'one taken off')
check(ys(route().waypoints) == '40 20 30', 'the route untouched by all of it')

RM.setEditorTarget('branch')
car.hooks = {}
RM.insertCheckpoint(1)
check(told() == 'Branch gates are placed against a slot, not in an order' and #route().branches == 1, 'none is inserted by order')
put(8, 0); RM.editorAdd(); RM.editorUndo()
check(slots(route().branches) == '1@3' and route().branchSlot == 2, 'undo takes the last, and the next goes on a free checkpoint')
RM.removeCheckpoint(1)
check(#route().branches == 0 and route().branchSlot == 1, 'remove works on the branch list too')
put(8, 0); RM.editorAdd(); RM.editorClear()
check(#route().branches == 0 and #route().waypoints == 3, 'clear drops the branch gates and no more')
build(0)
RM.setEditorTarget('branch'); car.hooks = {}
RM.editorAdd()
check(told() == 'Place the main route first', 'and there is none without a route')
car.hooks = {}
RM.addSector()
check(told() == 'Place the main route first', 'nor a sector')

-- ---------------------------------------------------------------------------
-- 4. The joker route, the pit stalls and the props
-- ---------------------------------------------------------------------------
build(2)
RM.setEditorTarget('joker')
put(20, 5); RM.editorAdd(); put(20, 15); RM.editorAdd()
RM.removeCheckpoint(1)
check(ys(route().jokerRoute) == '15' and route().jokerNext == 1, 'joker gates come out one at a time')
RM.editorUndo()
check(#route().jokerRoute == 0 and #route().waypoints == 2, 'and undo stays on the joker')
RM.setEditorTarget('pit')
put(30, 5); RM.editorAdd()
RM.setPitStallSize(1, 4, 7)
check(route().pitRoute[1].width == 4 and route().pitRoute[1].length == 7, 'a stall has its own size')
RM.setPitStallSize(5, 4, 7)
RM.editorClear()
check(#route().pitRoute == 0, 'and clear takes the stalls only')
RM.setEditorTarget('prop')
put(40, 5); RM.editorAdd(); RM.insertCheckpoint(1)
check(#route().props == 2, 'props placed and inserted')
local kind = route().props[1].kind
put(60, 50); RM.moveCheckpoint(1)
check(route().props[1].kind == kind and route().props[1].x > 50, 'one moved to the car keeps its kind')
RM.previewCheckpoint(1)
RM.editorClear()
check(#route().props == 0 and #route().waypoints == 2, 'and cleared on their own')

-- ---------------------------------------------------------------------------
-- 5. The grid
-- ---------------------------------------------------------------------------
RM.setEditorTarget('start')
put(0, 0, 0, 1)
RM.generateStartPositions(4, 8, 6)
check(#route().startPositions == 4 and route().gridGenerated == true, 'a grid of four')
local was = route().startPositions
local x3, y3 = was[3].x, was[3].y
RM.generateStartPositions(2, 10, 4, 3)
local now = route().startPositions
check(#now == 4 and now[1] == was[1] and now[2] == was[2], 'rebuilt from slot 3, what is before it kept')
check(near(now[3].y, y3) and near((now[3].x + now[4].x) / 2, x3), 'the new row centered on where slot 3 was')
RM.flipStartPositions(2, 99)
local s = route().startPositions
check(near(s[1].hy, 1) and near(s[2].hy, -1) and near(s[4].hy, -1), 'slots 2 on turned around')
check(told() == 'Turned 3 start position(s) around', 'and counted')
RM.flipStartPositions()
check(near(route().startPositions[1].hy, -1), 'all of them, when none are named')
RM.pickStartPosition(2, true)
put(50, 60, 1, 0); RM.moveStartPosition(2)
s = route()
check(near(s.startPositions[2].x, 50) and near(s.startPositions[2].hx, 1), 'one moved to the car')
check(s.gridGenerated == false, 'and the sliders let go of the grid')
check(#s.gridPicked == 1 and s.gridPicked[1] == 2, 'still picked')
RM.moveStartPosition(9)
RM.pickAllStartPositions(false)
car.hooks = {}
RM.movePickedStartPositions()
check(told() == 'Pick the slots to move first', 'moving the picked slots needs some')
put(70, 0); RM.insertCheckpoint(1)
check(#route().startPositions == 5 and near(route().startPositions[1].x, 70), 'a slot put in at pole')
RM.previewStartPosition(2)
check(near(veh.x, route().startPositions[2].x), 'preview stands the car on a slot')

-- ---------------------------------------------------------------------------
-- 6. With no car
-- ---------------------------------------------------------------------------
carless(function ()
  local n = #route().startPositions
  for _, c in ipairs({ { 'insertCheckpoint', 1 }, { 'moveStartPosition', 1 }, { 'generateStartPositions', 4 },
      { 'moveCheckpoint', 1 } }) do
    car.hooks = {}
    RM[c[1]](c[2])
    check(told() == 'Get in a vehicle first', c[1] .. ' asks for a car')
  end
  RM.pickStartPosition(1, true)
  car.hooks = {}
  RM.movePickedStartPositions()
  check(told() == 'Get in a vehicle first', 'and so does moving the picked slots')
  car.hooks = {}
  RM.previewStartPosition(1)
  check(told() == 'Could not move the vehicle', 'a preview says it could not')
  car.hooks = {}
  RM.previewCheckpoint(1)
  check(told() == 'Could not move the vehicle', 'of a gate too')
  RM.editorAdd()
  check(#route().startPositions == n, 'nothing was placed')
end)

-- ---------------------------------------------------------------------------
-- 7. Place mode on a build without its parts
-- ---------------------------------------------------------------------------
car.hooks = {}
RM.setNudgeMode(true)
check(route().nudgeOn == false and (told() or ''):find('Place mode cannot start, missing: ', 1, true) == 1, 'it says what is missing')

-- ---------------------------------------------------------------------------
-- 8. Closed while a session is running
-- ---------------------------------------------------------------------------
build(3)
RM.setFinishLine(1, 2, 3, 0, 5)
check(#route().waypoints == 1 and near(route().waypoints[1].hy, 1), 'a bare finish line, from the console')
build(3)
car.serverState({ phase = 'racing', totalLaps = 5, maxResets = -1, drivers = {} })
for _, c in ipairs({ { 'editorAdd' }, { 'editorUndo' }, { 'editorClear' }, { 'removeCheckpoint', 1 }, { 'insertCheckpoint', 1 },
    { 'moveCheckpoint', 1 }, { 'reorderCheckpoint', 1, 2 }, { 'setFinishLine', 0, 0 }, { 'setCheckpointWidth', 9 } }) do
  car.hooks = {}
  RM[c[1]](c[2], c[3])
  check(told() == 'Not while a session is running: end it first.', c[1] .. ' is refused during a session')
end
check(ys(route().waypoints) == '10 20 30' and route().width ~= 9, 'and the track is as it was')

done()
