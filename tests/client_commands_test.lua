-- Headless test for THE PANEL'S COMMANDS: what each one sends the server.
--
--   * Each sends the event and the fields it always has, bad input tidied.
--   * What cannot be right is refused here, and nothing is sent.
--   * With no server, nothing is sent: a few change this PC's own copy, so the
--     editor works offline.
--
-- tests/wiring_test.lua checks that the server has a handler for each event.
--
-- Run from the repo root: lua5.3 tests/client_commands_test.lua

local check, done = dofile('tests/lib/check.lua')('client_commands_test')
local car = dofile('tests/lib/client.lua')
local RM = car.RM
local NET = MPGameNetwork

local function same(a, b)
  if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end
local function show(v)
  if type(v) ~= 'table' then return tostring(v) end
  local out = {}
  for k, x in pairs(v) do out[#out + 1] = tostring(k) .. '=' .. show(x) end
  table.sort(out)
  return '{' .. table.concat(out, ' ') .. '}'
end
local function call(name, ...)
  car.sent, car.hooks = {}, {}
  RM[name](...)
  return car.sent
end
local function named(name, ...)
  local a = {}
  for i = 1, select('#', ...) do a[i] = show((select(i, ...))) end
  return name .. '(' .. table.concat(a, ', ') .. ')'
end

local function sends(event, payload, name, ...)
  local out = call(name, ...)
  local got = out[1] or {}
  check(#out == 1 and got.event == event and same(got.payload, payload),
    named(name, ...) .. ' sends ' .. event .. ' ' .. show(payload)
      .. ' (got ' .. #out .. ': ' .. tostring(got.event) .. ' ' .. show(got.payload) .. ')')
  MPGameNetwork = nil
  check(#call(name, ...) == 0, name .. ' sends nothing without a server')
  MPGameNetwork = NET
end
local function refuses(name, ...)
  check(#call(name, ...) == 0, named(name, ...) .. ' is refused')
end
local function route() RM.editorToggleVisualize(); return car.hooks[#car.hooks].payload end
local function told()
  for _, h in ipairs(car.hooks) do
    if h.event == 'RaceManagerEditorMsg' then return h.payload.msg end
  end
end

route()   -- the first route push also reports the grid's size, once

-- ---------------------------------------------------------------------------
-- 1. A press, and nothing to say with it
-- ---------------------------------------------------------------------------
for name, event in pairs({
  logout = 'RM_Logout', startQualifying = 'RM_StartQualifying', generateGrid = 'RM_GenerateGrid',
  startCountdown = 'RM_StartCountdown', startRace = 'RM_StartRace', caution = 'RM_Caution',
  restart = 'RM_Restart', cancelRestart = 'RM_CancelRestart', drawHeats = 'RM_DrawHeats',
  endRace = 'RM_EndRace', resetLeaderboard = 'RM_ResetLeaderboard',
  restartFromGrid = 'RM_RestartFromGrid', clearResults = 'RM_ClearResults',
  cupRequestState = 'RM_CupRequestState', cupReset = 'RM_CupReset',
  retire = 'RM_Retire', readyAll = 'RM_ReadyAll',
}) do sends(event, '', name) end

-- ---------------------------------------------------------------------------
-- 2. On or off
-- ---------------------------------------------------------------------------
for name, event in pairs({
  setPaceLap = 'RM_SetPaceLap', setJokerEnabled = 'RM_SetJokerEnabled', setJokerLap1 = 'RM_SetJokerLap1',
  setFreeStart = 'RM_SetFreeStart', setNametags = 'RM_SetNametags', setDrafting = 'RM_SetDrafting',
  setLuckyDog = 'RM_SetLuckyDog', setBlueFlags = 'RM_SetBlueFlags', setLapsBack = 'RM_SetLapsBack',
  cupSetEnabled = 'RM_CupSetEnabled', setGhostQuali = 'RM_SetGhostQuali',
}) do
  sends(event, { enabled = true }, name, true)
  sends(event, { enabled = false }, name, false)
  sends(event, { enabled = false }, name)
end
sends('RM_SetGhostQuali', { enabled = true, invisible = false }, 'setGhostQuali', true, 'yes')
sends('RM_SetResetMode', { refuel = true }, 'setResetRefuel', true)
sends('RM_SetResetMode', { refuel = false }, 'setResetRefuel', 'true')
sends('RM_SetSpectating', { spectating = true }, 'setSpectating', true)
sends('RM_SetReadyCheck', { on = false }, 'setReadyCheck', 1)
sends('RM_SetOnlineFeatures', { on = true }, 'setOnlineFeatures', true)
refuses('setOnlineFeatures', 'true')
sends('RM_SetResultsSave', { laps = false }, 'setResultsSave', 'laps', false)
refuses('setResultsSave', 'laps', 'false')
refuses('setResultsSave', 'elsewhere', true)

-- ---------------------------------------------------------------------------
-- 3. Signing in
-- ---------------------------------------------------------------------------
check(same(call('login', 'pw')[1], { event = 'RM_Login', payload = { password = 'pw' } }), 'login sends the password')
sends('RM_ChangePassword', { password = 'new', role = 'admin' }, 'changePassword', 'new')
sends('RM_ChangePassword', { password = 'new', role = 'moderator' }, 'changePassword', 'new', 'moderator', true)
sends('RM_ChangePassword', { password = '', role = 'moderator', dropListed = true }, 'changePassword', '', 'moderator', true)
refuses('changePassword', '')
check(told() == 'Enter a new password first', 'an empty admin password is said to be missing')
sends('RM_SetAccount', { name = 'Ada', list = 'admins' }, 'setAccount', 'Ada', 'admins')
sends('RM_SetAccount', { name = 'Ada', list = 'moderators', remove = true }, 'setAccount', 'Ada', 'owners', true)

-- ---------------------------------------------------------------------------
-- 4. The session's rules
-- ---------------------------------------------------------------------------
sends('RM_SetTotalLaps', { laps = 7 }, 'setTotalLaps', '7.9')
refuses('setTotalLaps', 0)
sends('RM_SetMaxResets', { maxResets = 3 }, 'setMaxResets', 3)
sends('RM_SetMaxResets', { maxResets = -1 }, 'setMaxResets', -5)
sends('RM_SetResetMode', { mode = 'checkpoint' }, 'setResetMode', 'checkpoint')
sends('RM_SetResetMode', { mode = 'inplace' }, 'setResetMode', 'elsewhere')
sends('RM_SetCheckpointSkip', { enabled = true, warnings = 2, type = 'lift', penaltySec = 7.5, liftSec = 3,
  liftWindow = 40, pitServe = 'optional', pitLaps = 4, liftUnserved = 'black' },
  'setCheckpointSkip', true, 2.7, 'lift', 7.5, 3, 40.2, 'optional', 4.9, 'black')
do
  local p = call('setCheckpointSkip', nil, nil, 'odd', nil, nil, nil, 'odd', nil, 'odd')[1].payload
  check(p.enabled == false and p.type == 'time' and p.pitServe == nil and p.pitLaps == nil and p.liftUnserved == nil,
    'checkpoint skips: words it does not know are left out')
  check(type(p.warnings) == 'number' and type(p.penaltySec) == 'number' and type(p.liftSec) == 'number'
    and type(p.liftWindow) == 'number', 'and numbers left out are the ones in force')
end
sends('RM_SetJokerExtra', { mode = 'time', seconds = 10 }, 'setJokerExtra', 'time', '10')
sends('RM_SetJokerExtra', { seconds = 5 }, 'setJokerExtra', 'odd', 5)
sends('RM_SetCrashDamage', { mode = 'matching' }, 'setCrashDamage', 'matching')
sends('RM_SetJumpStart', { mode = 'joker' }, 'setJumpStart', 'joker')
sends('RM_SetJumpStart', { seconds = 5 }, 'setJumpStart', 'dsq', 5)
sends('RM_SetResetPenalty', { enabled = true, seconds = 5, serve = 'required', laps = 2, tail = false, before = 10 },
  'setResetPenalty', 'true', 5, 'required', 2, 'false', 10)
sends('RM_SetResetPenalty', {}, 'setResetPenalty', nil, nil, 'odd', nil, 'odd')
sends('RM_SetTrackLimits', { enabled = true }, 'setTrackLimits', true)
sends('RM_SetTrackLimits', { warnings = 4, keep = 90 }, 'setTrackLimits', nil, 4, '90')
sends('RM_SetTrackLimits', { enabled = false }, 'setTrackLimits', 'false', 'odd')
sends('RM_SetPitStart', { session = 'race', enabled = true, order = 'assigned' }, 'setPitStart', 'race', true, 'assigned')
sends('RM_SetPitStart', { session = 'quali' }, 'setPitStart', 'quali', nil, 'odd')
refuses('setPitStart', 'derby', true)
sends('RM_SetPitStopRule', { required = 1, missed = 'dsq', seconds = 30, wrongStall = 5, repair = 10, fuel = 3,
  fuelTank = 12, tires = 2, tireSet = 6, allowFuel = true, allowTires = false, allowRepair = true,
  tireChange = 'pair', lockPlan = true, fuelLimit = 40 },
  'setPitStopRule', 1, 'dsq', 30, 5, 10, 3, 12, 2, 6, { fuel = true, repair = true, lock = true }, 'pair', 40)
do
  local p = call('setPitStopRule', nil, 'odd', nil, nil, nil, nil, nil, nil, nil, 'odd', 'odd')[1].payload
  check(p.missed == nil and p.tireChange == nil and not p.allowFuel and not p.lockPlan,
    'mandatory stops: what it does not know is left out')
end
sends('RM_SetTireWear', { on = true, warmup = false, rate = 150, hotGrip = 80 },
  'setTireWear', { on = true, warmup = 'yes', rate = '150', hotGrip = 80, other = 1 })
refuses('setTireWear', 'on')
sends('RM_SetRaceLimits', { laps = 0, seconds = 600, mode = 'timed' }, 'setRaceLimits', -3, 600.9, 'timed')
sends('RM_SetRaceLimits', { laps = 5, seconds = 0, mode = 'laps' }, 'setRaceLimits', 5, nil, 'odd')
sends('RM_SetFinishRule', { after = 1, seconds = 0 }, 'setFinishRule', 0, -1)
sends('RM_SetQualiLimits', { laps = 3, seconds = 300 }, 'setQualiLimits', 3.5, 300)

-- ---------------------------------------------------------------------------
-- 5. The grid, the heats and the drivers on them
-- ---------------------------------------------------------------------------
for _, mode in ipairs({ 'quali', 'random', 'custom', 'reverse', 'heats', 'points', 'pointsrev' }) do
  sends('RM_SetGridMode', { mode = mode }, 'setGridMode', mode)
end
sends('RM_SetGridMode', { mode = 'quali' }, 'setGridMode', 'odd')
sends('RM_SetDriverGrid', { pid = 0, slot = 2 }, 'setDriverGridSlot', 0, 2.8)
refuses('setDriverGridSlot', nil, 2)
refuses('setDriverGridSlot', -1, 2)
refuses('setDriverGridSlot', 0, 0)
sends('RM_SetAlias', { target = 0, alias = 'Ada' }, 'setAlias', '0', 'Ada')
refuses('setAlias', nil, 'Ada')
refuses('setAlias', -1, 'Ada')
sends('RM_SetHeats', { count = 2, transfer = 0, laps = 4 }, 'setHeats', 2.9, -1, 4)
sends('RM_SetHeats', { count = 0, transfer = 0 }, 'setHeats')
sends('RM_SetHeatDraw', { mode = 'points' }, 'setHeatDraw', 'points')
sends('RM_SetHeatCurrent', { heat = 0 }, 'setHeatCurrent', -1)
sends('RM_SetReady', { ready = true }, 'setReady')
sends('RM_SetReady', { ready = false }, 'setReady', false)
sends('RM_SetReady', { ready = true, pid = 3 }, 'readyDriver', '3')
refuses('readyDriver', 'Ada')
sends('RM_JoinField', '', 'joinField')
sends('RM_JoinField', { pid = 3 }, 'placeDriver', 3)
refuses('placeDriver')
sends('RM_SetAdminEntry', { pid = 3, on = true }, 'addDriver', 3)
sends('RM_SetAdminEntry', { pid = 3, on = false }, 'addDriver', 3, false)

-- ---------------------------------------------------------------------------
-- 6. The caution and the pit lane
-- ---------------------------------------------------------------------------
sends('RM_SetFlag', { flag = 'red' }, 'setFlag', 'red')
refuses('setFlag', 'blue')
sends('RM_SetCautionMode', { mode = 'call' }, 'setCautionMode', 'call')
refuses('setCautionMode', 'odd')
sends('RM_SetCautionSpeed', { speed = 50, unit = 'mph' }, 'setCautionSpeed', '50', 'mph')
refuses('setCautionSpeed', 50, 'knots')
sends('RM_SetCautionSpeed', { warn = true }, 'setCautionSpeedWarn', true)
sends('RM_SetCautionSpeed', { limiter = false }, 'setCautionSpeedLimiter')
sends('RM_SetCautionSpeed', { leader = true }, 'setCautionSpeedLeader', true)
sends('RM_SetCautionSpeed', { leader = false, only = false }, 'setCautionHold', 'field')
sends('RM_SetCautionSpeed', { leader = true, only = false }, 'setCautionHold', 'pack')
sends('RM_SetCautionSpeed', { leader = true, only = true }, 'setCautionHold', 'leader')
refuses('setCautionHold', 'odd')
sends('RM_SetCautionSpeed', { gap = 20 }, 'setCautionCatchGap', '20')
refuses('setCautionCatchGap', 'far')
sends('RM_SetPitSpeed', { speed = 60, unit = 'kmh' }, 'setPitSpeed', 60, 'kmh')
refuses('setPitSpeed', 'slow', 'kmh')
sends('RM_SetPitSpeed', { limiter = true }, 'setPitSpeedLimiter', true)
sends('RM_SetPitSpeed', { radius = 15 }, 'setPitLaneRadius', 15)
refuses('setPitLaneRadius')
sends('RM_SetCautionLastLaps', { laps = 0 }, 'setCautionLastLaps', 'none')
sends('RM_SetGwcAttempts', { attempts = 2 }, 'setGwcAttempts', 2)
sends('RM_AdjustLaps', { laps = -1 }, 'adjustLaps', '-1')

-- ---------------------------------------------------------------------------
-- 7. Race control on one driver
-- ---------------------------------------------------------------------------
sends('RM_Steward', { pid = 0, action = 'black', seconds = 10, reason = ('x'):rep(60), report = 4 },
  'steward', 0, 'black', 10, ('x'):rep(80), 4)
refuses('steward', 0, 'explode')
refuses('steward', nil, 'dq')
sends('RM_Steward', { pid = 1, action = 'lap', laps = -2 }, 'stewardLap', 1, -2)
refuses('stewardLap', 1, 0)
refuses('stewardLap', 1, 0 / 0)
sends('RM_Steward', { pid = 1, action = 'time', seconds = -5, reason = 'contact' }, 'stewardTime', 1, -5, 'contact')
refuses('stewardTime', 1, 0)
sends('RM_Steward', { pid = 1, action = 'place', pos = 3 }, 'stewardPlace', 1, 3)
refuses('stewardPlace', 1, 0)
sends('RM_SetBlackFlag', { seconds = 12, laps = 2 }, 'setBlackFlag', 12.6, 2)

-- ---------------------------------------------------------------------------
-- 8. The cup and the roster
-- ---------------------------------------------------------------------------
sends('RM_CupStart', { name = 'Winter' }, 'cupStart', 'Winter')
sends('RM_CupSetPreset', { preset = 'f1', target = 'race' }, 'cupSetPreset', 'f1')
sends('RM_CupSetPreset', { preset = 'f1', target = 'derby' }, 'cupSetPreset', 'f1', 'derby')
sends('RM_CupSavePreset', { name = 'Ours' }, 'cupSavePreset', 'Ours')
sends('RM_CupDeletePreset', { preset = 'ours' }, 'cupDeletePreset', 'ours')
for name, field in pairs({ cupSetRacePoints = 'race', cupSetDerbyPoints = 'derby', cupSetDragPoints = 'drag',
    cupSetQualiPoints = 'quali' }) do
  sends('RM_CupSetScoring', { [field] = { 25, 18, 0 } }, name, '25, 18.9,x')
  sends('RM_CupSetScoring', { [field] = {} }, name, '')
end
sends('RM_CupSetScoring', { bonus = { pole = 3 } }, 'cupSetBonus', 'pole', 3.2)
sends('RM_CupSetScoring', { bonus = { pole = 0 } }, 'cupSetBonus', 'pole', -3)
refuses('cupSetBonus', '', 3)
sends('RM_CupSetScoring', { dnfScoring = 'held' }, 'cupSetDnfScoring', 'held')
refuses('cupSetDnfScoring', 'odd')
sends('RM_CupSetScoring', { fastestLapRequiresFinish = true }, 'cupSetFastestLapRule', true)
sends('RM_RosterAdd', { name = 'Ada' }, 'rosterAdd', 'Ada')
refuses('rosterAdd', '')
sends('RM_CupBindDriver', { pid = 0, entryId = 4 }, 'cupBindDriver', 0, 4)
refuses('cupBindDriver', -1, 4)
sends('RM_CupForgetDriver', { entryId = 4 }, 'cupForgetDriver', '4')
refuses('cupForgetDriver')
sends('RM_CupAdjust', { entryId = 4, delta = -10, reason = 'contact' }, 'cupAdjust', 4, -10, 'contact')
refuses('cupAdjust', 4, 0)
sends('RM_CupRemoveAdjust', { entryId = 4, index = 1 }, 'cupRemoveAdjust', 4, 1)
refuses('cupRemoveAdjust', 4)
sends('RM_CupDropRound', { entryId = 4, round = 2 }, 'cupDropRound', 4, 2)
refuses('cupDropRound', nil, 2)

-- ---------------------------------------------------------------------------
-- 9. With no car
-- ---------------------------------------------------------------------------
do
  local realBe, realPlayer, realAll = be, getPlayerVehicle, getAllVehicles
  be = { getPlayerVehicle = function () end }
  getPlayerVehicle, getAllVehicles = function () end, function () return {} end
  refuses('setReady', true)
  refuses('joinField')
  check(#call('setReady', false) == 1, 'not ready needs no car')
  be, getPlayerVehicle, getAllVehicles = realBe, realPlayer, realAll
end

-- ---------------------------------------------------------------------------
-- 10. Asking for everything again
-- ---------------------------------------------------------------------------
do
  local out = call('requestState')
  check(#out == 3 and out[1].event == 'RM_RequestState' and out[1].payload == ''
    and out[2].event == 'RM_RequestLayouts' and out[3].event == 'RM_CupRequestState',
    'requestState asks for the state, the layouts and the cup')
  car.loadCircuit()
  check(same(call('requestState')[1].payload, { haveTrack = true }), 'and says when a track is already here')
end

-- ---------------------------------------------------------------------------
-- 11. Offline: this PC's own copy
-- ---------------------------------------------------------------------------
MPGameNetwork = nil
call('login', 'anything')
check(route().isAdmin == true and route().role == 'admin', 'login is granted, for the editor')
call('logout')
check(route().isAdmin == false and route().role == nil, 'and logout takes it back')
call('requestState')
check(route().isAdmin == true, 'asking for the state grants it as well')
call('setMaxResets', 4); check(route().maxResets == 4, 'the reset allowance is kept')
call('setResetMode', 'checkpoint'); check(route().resetMode == 'checkpoint', 'and what a reset does')
call('setResetRefuel', false); check(route().resetRefuel == false, 'and whether it refuels')
call('setPaceLap', true); check(route().paceLap == true, 'and the pace lap')
call('setJokerEnabled', true); check(route().jokerEnabled == true, 'and the joker')
for name, args in pairs({ setCheckpointSkip = { true, 2 }, setJokerLap1 = { true }, setGhostQuali = { true, true },
    setBlackFlag = { 10, 3 }, setDrafting = { false } }) do
  check(#call(name, args[1], args[2]) == 0, name .. ' is taken offline, and sends nothing')
end
for name, text in pairs({ cupStart = 'Cup points need a BeamMP server', rosterAdd = 'The roster needs a BeamMP server' }) do
  call(name, 'Ada')
  check(told() == text, name .. ' says it needs a server')
end
call('cupBindDriver', 1, 1); check(told() == 'Driver assignment needs a BeamMP server', 'and so does cupBindDriver')
call('setAlias', 1, 'Ada'); check(told() == 'Display names need a BeamMP server', 'and setAlias')
MPGameNetwork = NET

done()
