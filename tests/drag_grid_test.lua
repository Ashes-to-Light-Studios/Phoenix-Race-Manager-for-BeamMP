-- Headless test for the DRAG GRID and the admin's hand on the ladder
-- (server/RaceManager/drag.lua):
--   * Generate Drag Grid: every pass of the round on the start positions,
--     paired, in running order, held; Stage moves the grid up a group a pass.
--   * Re-pairing: two drivers in passes still to run trade places.
--   * Stage a pass out of running order; rerun a pass (its result void, every
--     record it changed put back).
--   * Repair / refuel on the strip ride every placement.
-- Run from the repo root: lua5.3 tests/drag_grid_test.lua

local connected = {}
local lastDrag = nil
local laneAssign = {}    -- [pid] = last RM_DragLane payload
local spectated  = {}    -- [pid] = last RM_ForceSpectate payload
local lastChat = nil
local hostedMap = '/levels/gridmap_v2/info.json'

MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (_, msg) lastChat = msg end,
  GetPlayers = function ()
    local t = {}
    for id, name in pairs(connected) do t[id] = name end
    return t
  end,
  TriggerClientEvent = function (target, event, payload)
    if event == 'RM_DragUpdate' then
      if lastDrag == nil then lastDrag = payload
      else for k, v in pairs(payload) do lastDrag[k] = v end end
    end
    if event == 'RM_DragLane' then laneAssign[target] = payload end
    if event == 'RM_ForceSpectate' then spectated[target] = payload end
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  Settings = { Map = 0 },
  Get = function () return hostedMap end,
}

Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}

dofile('server/RaceManager/main.lua')

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

local ADMIN = 1
RM_onLogin(ADMIN, '{"password":"phoenix"}')
RM_onSetReadyCheck(ADMIN, '{"on":false}')

-- Two lanes side by side at y = 0, and the grid behind them in pairs.
local function loadStrip(spots)
  local starts = {}
  for i = 1, spots do
    local row = math.floor((i - 1) / 2)
    starts[#starts + 1] = string.format('{"x":%d,"y":%d,"z":0,"hx":0,"hy":1}',
      ((i - 1) % 2) * 4, -row * 10)
  end
  RM_onSaveLayout(ADMIN, '{"name":"Grid Strip ' .. spots .. '","width":20,"height":8,"depth":2,'
    .. '"pointToPoint":true,"confirmDrop":true,'
    .. '"checkpoints":[{"x":0,"y":20,"z":0,"hx":0,"hy":1},{"x":0,"y":400,"z":0,"hx":0,"hy":1}],'
    .. '"startPositions":[' .. table.concat(starts, ',') .. ']}')
  RM_onLoadLayout(ADMIN, '{"name":"Grid Strip ' .. spots .. '"}')
end

local function fieldOf(n)
  connected = {}
  for i = 1, n do connected[i] = 'Driver' .. i end
end

local function runTree()
  for _ = 1, 24 do
    if lastDrag.dragPhase ~= 'tree' then break end
    RM_DragTick()
  end
end
local function clearResult()
  for _ = 1, 80 do
    if lastDrag.dragPhase ~= 'result' then break end
    RM_DragTick()
  end
end
-- Under 'order' seeding the seed is the player id.
local function entrant(seed)
  for _, e in ipairs(lastDrag.entrants) do if e.seed == seed then return e end end
end
local function board(round) return lastDrag.board[round or lastDrag.round] end
local function laneSeeds(pass, round)
  local out = {}
  for i, ln in ipairs(board(round).passes[pass].lanes) do out[i] = ln.seed end
  return out
end
-- Run the staged pass: lane `winLane` takes it, everybody else is slower.
local function runStaged(winLane)
  RM_onDragRun(ADMIN)
  runTree()
  for i, ln in ipairs(lastDrag.current.lanes) do
    local et = (i == (winLane or 1)) and 10.0 or (11.0 + i)
    RM_onDragResult(ln.seed, string.format('{"rt":0.1000,"et":%.4f,"speed":130.00}', et))
  end
end

-- ---------------------------------------------------------------------------
print('--- repair and refuel are on until switched off ---')
-- ---------------------------------------------------------------------------
loadStrip(8)
fieldOf(8)
RM_onDragSetConfig(ADMIN, '{"format":"single","lanes":2,"advance":1,"seed":"order",'
  .. '"holdResult":1,"timeout":30,"stageMode":"hold"}')
RM_onDragRequestState(ADMIN)
check(lastDrag.repair == true and lastDrag.refuel == true, 'repair and refuel default on')
RM_onDragSetConfig(ADMIN, '{"repair":false}')
check(lastDrag.repair == false and lastDrag.refuel == true, 'repair switches off on its own')
RM_onDragSetConfig(ADMIN, '{"refuel":false}')
check(lastDrag.repair == false and lastDrag.refuel == false, 'and refuel too')
RM_onDragSetConfig(2, '{"repair":true}')
check(lastDrag.repair == false, 'a non-admin cannot switch it')
RM_onDragSetConfig(ADMIN, '{"format":"single"}')
check(lastDrag.repair == false, 'and a config without it leaves it alone')

-- ---------------------------------------------------------------------------
print('--- Generate Drag Grid pairs the round onto the start positions ---')
-- ---------------------------------------------------------------------------
RM_onDragGrid(ADMIN)
check(lastDrag.dragPhase == 'idle', 'no grid without a ladder')
RM_onDragBuild(ADMIN, '')
check(#lastDrag.entrants == 8 and #board().passes == 4, 'eight cars, four passes')
laneAssign, spectated = {}, {}
RM_onDragGrid(2)
check(next(laneAssign) == nil, 'a non-admin cannot generate the grid')
RM_onDragGrid(ADMIN)
for k = 1, 4 do
  for i, seed in ipairs(laneSeeds(k)) do
    local a = laneAssign[seed]
    local want = (k - 1) * 2 + i
    check(a and a.lineup == true and a.hold == true,
      'pass ' .. k .. ' lane ' .. i .. ' is put on the grid and held')
    check(a and a.slot == want, 'pass ' .. k .. ' lane ' .. i .. ' on spot ' .. want
      .. ', got ' .. tostring(a and a.slot))
    check(a and a.repair == false and a.refuel == false, 'the grid placement carries repair and refuel')
    check(entrant(seed).grid == want, 'the board shows their grid spot')
  end
end
local s1 = laneSeeds(1)
check(laneAssign[s1[1]].vs == 'Driver' .. s1[2], 'each car is told who it faces')
check(lastDrag.dragPhase == 'ready', 'the grid does not stage anything')
check(next(spectated) == nil, 'and nobody stands down')

-- ---------------------------------------------------------------------------
print('--- Stage takes the front pair and the grid stays put behind it ---')
-- ---------------------------------------------------------------------------
laneAssign, spectated = {}, {}
RM_onDragStage(ADMIN)
check(lastDrag.dragPhase == 'staging' and lastDrag.passIndex == 1, 'pass 1 is staged')
for i, seed in ipairs(laneSeeds(1)) do
  local a = laneAssign[seed]
  check(a and a.lineup == nil and a.lane == i, 'pass 1 lane ' .. i .. ' goes onto its lane')
  check(a and a.repair == false and a.refuel == false, 'and the lane placement carries the switches')
end
for k = 2, 4 do
  for _, seed in ipairs(laneSeeds(k)) do
    check(laneAssign[seed] == nil, 'pass ' .. k .. ' is already on its spot: not moved again')
    check(spectated[seed] == nil, 'pass ' .. k .. ' waits on the grid, not stood down')
  end
end

-- ---------------------------------------------------------------------------
print('--- re-pairing ---')
-- ---------------------------------------------------------------------------
local before3, before4 = laneSeeds(3), laneSeeds(4)
laneAssign = {}
RM_onDragSwap(ADMIN, string.format('{"a":%d,"b":%d}', before3[1], before4[1]))
check(laneSeeds(3)[1] == before4[1] and laneSeeds(4)[1] == before3[1],
  'two drivers in passes still to run trade places')
check(laneAssign[before4[1]] and laneAssign[before4[1]].slot == 5,
  'the grid follows: the driver moved into pass 3 goes to its spot')
check(laneAssign[before3[1]] and laneAssign[before3[1]].slot == 7,
  'and the one moved into pass 4 to its')
check(laneAssign[before3[2]] == nil, 'their opponents stay where they are')
local onStrip = laneSeeds(1)
RM_onDragSwap(ADMIN, string.format('{"a":%d,"b":%d}', onStrip[1], before3[2]))
check(laneSeeds(1)[1] == onStrip[1], 'the pass on the strip cannot be re-paired')
RM_onDragSwap(2, string.format('{"a":%d,"b":%d}', laneSeeds(3)[1], laneSeeds(3)[2]))
check(laneSeeds(3)[1] == before4[1], 'a non-admin cannot re-pair')
RM_onDragSwap(ADMIN, string.format('{"a":%d,"b":%d}', laneSeeds(3)[1], laneSeeds(3)[2]))
check(laneSeeds(3)[2] == before4[1], 'two in one pass trade lanes')

-- ---------------------------------------------------------------------------
print('--- the grid moves up a group each pass ---')
-- ---------------------------------------------------------------------------
runStaged(1)
clearResult()
check(lastDrag.dragPhase == 'ready' and lastDrag.passIndex == 2, 'pass 1 is run, pass 2 is next')
-- A rerun after a restart needs what the pass changed: it goes to disk.
local saved = io.open('Resources/Server/PhoenixRM Server/Data/dragLadder.json', 'r')
local text = saved and saved:read('*a') or ''
if saved then saved:close() end
check(text:find('"before"', 1, true) ~= nil, 'a run pass saves what it changed, for a rerun')
laneAssign = {}
RM_onDragStage(ADMIN)
for i, seed in ipairs(laneSeeds(3)) do
  check(laneAssign[seed] and laneAssign[seed].slot == 2 + i,
    'pass 3 lane ' .. i .. ' moves up to spot ' .. (2 + i))
end
for i, seed in ipairs(laneSeeds(4)) do
  check(laneAssign[seed] and laneAssign[seed].slot == 4 + i,
    'pass 4 lane ' .. i .. ' moves up to spot ' .. (4 + i))
end

-- ---------------------------------------------------------------------------
print('--- rerun from the result hold ---')
-- ---------------------------------------------------------------------------
local p2 = laneSeeds(2)
RM_onDragRerun(ADMIN, '{"pass":2}')
check(lastDrag.dragPhase == 'staging', 'no rerun while the pass is on the strip')
runStaged(1)
check(lastDrag.dragPhase == 'result', 'pass 2 is in')
check(entrant(p2[1]).wins == 1 and entrant(p2[2]).status == 'out', 'lane 1 won it, lane 2 is out')
RM_onDragRerun(2, '{"pass":2}')
check(lastDrag.dragPhase == 'result', 'a non-admin cannot rerun')
RM_onDragRerun(ADMIN, '{"pass":2}')
check(lastDrag.dragPhase == 'ready', 'a rerun puts the ladder back to ready')
check(board().passes[2].done == false, 'the pass is to run again')
check(lastDrag.passIndex == 2, 'and is the one pointed at')
check(entrant(p2[1]).wins == 0 and entrant(p2[1]).passes == 0, 'the winner\'s record is back')
check(entrant(p2[2]).status == 'in' and entrant(p2[2]).losses == 0, 'and the loser is back in')
check(entrant(p2[1]).bestET == nil, 'a best ET from the void pass is gone')
RM_onDragStage(ADMIN)
check(lastDrag.passIndex == 2, 'Stage calls the rerun pass')
runStaged(2)
clearResult()
check(entrant(p2[2]).wins == 1 and entrant(p2[1]).status == 'out', 'the rerun result stands')

-- ---------------------------------------------------------------------------
print('--- a pass out of running order, and a rerun between passes ---')
-- ---------------------------------------------------------------------------
check(lastDrag.passIndex == 3, 'pass 3 would be next')
laneAssign = {}
RM_onDragStage(ADMIN, '{"pass":9}')
check(lastDrag.dragPhase == 'ready', 'a pass that does not exist is refused')
RM_onDragStage(ADMIN, '{"pass":1}')
check(lastDrag.dragPhase == 'ready', 'so is one already run')
RM_onDragStage(ADMIN, '{"pass":4}')
check(lastDrag.dragPhase == 'staging' and lastDrag.passIndex == 4, 'pass 4 is staged out of order')
for i, seed in ipairs(laneSeeds(3)) do
  check(entrant(seed).grid == 2 + i and spectated[seed] == nil,
    'the pass it jumped waits first on the grid, spot ' .. (2 + i))
end
runStaged(1)
clearResult()
check(lastDrag.dragPhase == 'ready' and lastDrag.passIndex == 3, 'pass 3 is next after it')
local p1 = laneSeeds(1)
local w1 = entrant(p1[1]).wins
RM_onDragRerun(ADMIN, '{"pass":1}')
check(board().passes[1].done == false and lastDrag.passIndex == 1,
  'between passes any run pass of the round can be rerun')
check(entrant(p1[1]).wins == w1 - 1 and entrant(p1[2]).status == 'in', 'its records go back')
RM_onDragStage(ADMIN)
runStaged(1)
clearResult()
RM_onDragStage(ADMIN)
check(lastDrag.passIndex == 3, 'then pass 3')
runStaged(1)
clearResult()
check(lastDrag.round == 2 and #board().passes == 2, 'the round closes and the semifinal is drawn')

-- ---------------------------------------------------------------------------
print('--- the last pass of a round can be rerun while its result is up ---')
-- ---------------------------------------------------------------------------
RM_onDragStage(ADMIN); runStaged(1); clearResult()
RM_onDragStage(ADMIN); runStaged(1)
check(lastDrag.dragPhase == 'result' and lastDrag.roundCount == 2, 'the last semifinal is in')
RM_onDragRerun(ADMIN, '{"pass":2}')
check(lastDrag.dragPhase == 'ready' and lastDrag.roundCount == 2,
  'rerun before the hold ends: the final is not drawn')
RM_onDragStage(ADMIN); runStaged(2); clearResult()
check(lastDrag.roundCount == 3 and lastDrag.roundLabel == 'Final', 'run again, the final is drawn')

-- ---------------------------------------------------------------------------
print('--- practice fills the lanes, not the grid ---')
-- ---------------------------------------------------------------------------
RM_onDragClear(ADMIN)
RM_onDragPractice(ADMIN)
check(lastDrag.practice == true and #lastDrag.current.lanes == 2,
  'a practice pass on an eight-spot strip with two lanes runs two cars, got '
  .. tostring(lastDrag.current and #lastDrag.current.lanes))
RM_onDragAbort(ADMIN)

-- ---------------------------------------------------------------------------
print('--- Clear Ladder lets the grid go ---')
-- ---------------------------------------------------------------------------
RM_onDragBuild(ADMIN, '')
RM_onDragGrid(ADMIN)
laneAssign = {}
RM_onDragClear(ADMIN)
local let = 0
for pid in pairs(connected) do
  if laneAssign[pid] and laneAssign[pid].release == true then let = let + 1 end
end
check(let == 8, 'every gridded car is released, got ' .. let)

-- ---------------------------------------------------------------------------
print('--- no spare spots: no grid, and the strip stands everybody down ---')
-- ---------------------------------------------------------------------------
loadStrip(3)
fieldOf(4)
RM_onDragBuild(ADMIN, '')
laneAssign, spectated = {}, {}
lastChat = nil
RM_onDragGrid(ADMIN)
local gridded = 0
for _, a in pairs(laneAssign) do if a.lineup then gridded = gridded + 1 end end
check(gridded == 2, 'three spots hold the front pass only, got ' .. gridded)
laneAssign, spectated = {}, {}
RM_onDragStage(ADMIN)
local down = 0
for pid in pairs(connected) do if spectated[pid] then down = down + 1 end end
check(down == 2, 'with no whole group of spots spare, the next pass stands down, got ' .. down)

print(string.format('\n%d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
