-- Headless test for THE GARAGE LIST TAB, client half: what its buttons send,
-- the results copies on this PC, and deleting a refused car. How the car is
-- read is tests/garage_test.lua.
--
-- Run from the repo root: lua5.3 tests/garage_client_test.lua

local check, done = dofile('tests/lib/check.lua')('garage_client_test')
local logged = {}
local car = dofile('tests/lib/client.lua')
local RM = car.RM
local NET = MPGameNetwork
log = function (_, _, text) logged[#logged + 1] = text end

local function sent(event)
  for i = #car.sent, 1, -1 do if car.sent[i].event == event then return car.sent[i].payload end end
end
local function notice()
  for i = #car.hooks, 1, -1 do
    if car.hooks[i].event == 'RaceManagerNotice' then return car.hooks[i].payload.msg end
  end
end
local function call(name, ...) car.sent, car.hooks, logged = {}, {}, {}; return RM[name](...) end

-- ---------------------------------------------------------------------------
-- 1. The buttons
-- ---------------------------------------------------------------------------
for _, c in ipairs({
  { 'clearGarage', {}, 'RM_ClearGarage', '' },
  { 'removeGarageEntry', { 2.7 }, 'RM_RemoveGarageEntry', { index = 2 } },
  { 'setGarageEnforce', { true }, 'RM_SetGarageEnforce', { enabled = true } },
  { 'setGarageMode', { 'strict' }, 'RM_SetGarageMode', { mode = 'strict' } },
  { 'setGarageClass', { 2, 'GT3' }, 'RM_SetGarageClass', { index = 2, class = 'GT3' } },
  { 'setGarageName', { 2, 'New', 'Old' }, 'RM_SetGarageName', { index = 2, name = 'New', was = 'Old' } },
  { 'saveGarageSet', { 'GT3' }, 'RM_SaveGarageSet', { name = 'GT3' } },
  { 'loadGarageSet', { 'GT3', true }, 'RM_LoadGarageSet', { name = 'GT3', append = true } },
  { 'loadGarageSet', { 'GT3', 1 }, 'RM_LoadGarageSet', { name = 'GT3', append = false } },
  { 'deleteGarageSet', { 'GT3' }, 'RM_DeleteGarageSet', { name = 'GT3' } },
  { 'rulesetAction', { 'load', 'Cup' }, 'RM_Rules', { op = 'load', name = 'Cup' } },
  { 'loopOp', { '{"op":"skip"}' }, 'RM_Loop', '{"op":"skip"}' },
}) do
  call(c[1], c[2][1], c[2][2], c[2][3])
  local got, same = sent(c[3]), #car.sent == 1
  if type(c[4]) == 'table' then
    for k, v in pairs(c[4]) do same = same and type(got) == 'table' and got[k] == v end
  else same = same and got == c[4] end
  check(same, c[1] .. ' sends ' .. c[3])
  MPGameNetwork = nil
  call(c[1], c[2][1], c[2][2], c[2][3])
  check(#car.sent == 0, c[1] .. ' sends nothing without a server')
  MPGameNetwork = NET
end
call('removeGarageEntry', 0)
check(#car.sent == 0, 'removing entry 0 is refused')

-- ---------------------------------------------------------------------------
-- 2. The results copies on this PC
-- ---------------------------------------------------------------------------
call('clearLocalResults')
check(notice() == 'This build has no file access, so the copies cannot be removed', 'no file access is said')

local disk, asked, stuck = {}, {}, {}
FS = {
  directoryCreate = function (_, path) asked[#asked + 1] = path end,
  getFileRealPath = function (_, path) return 'C:/user/' .. path end,
  findFiles = function (_, dir, pattern, depth)
    asked[#asked + 1] = dir .. ' ' .. pattern .. ' ' .. depth
    return disk[pattern]
  end,
  removeFile = function (_, path)
    if stuck[path] then error('in use') end
    asked[#asked + 1] = 'removed ' .. path
  end,
}
local DIR = RM.RESULTS_LOCAL_DIR
call('clearLocalResults')
check(notice() == 'You had no saved results copies to clear', 'an empty folder is said to be empty')
check(asked[1] == DIR .. ' *.txt 0' and asked[2] == DIR .. ' *.json 0', 'only its own folder is searched, for .txt and .json')
-- A hole in the list, as one from C may have.
disk = { ['*.txt'] = { [1] = 'a.txt', [3] = 'b.txt' }, ['*.json'] = { 'a.json' } }
asked = {}
call('clearLocalResults')
check(notice() == 'Your results copies cleared: 3 files removed from this PC', 'every copy goes, past a hole in the list')
disk = { ['*.txt'] = { 'a.txt' } }
call('clearLocalResults')
check(notice() == 'Your results copies cleared: 1 file removed from this PC', 'one is one file')
disk, stuck = { ['*.txt'] = { 'a.txt', 'b.txt' } }, { ['b.txt'] = true }
call('clearLocalResults')
check(notice() == 'Cleared 1 of 2 results copies: the rest could not be deleted', 'one in use is not said to be gone')
local findFiles = FS.findFiles
FS.findFiles = function () error('no such folder') end
call('clearLocalResults')
check(notice() == 'Could not read your results folder', 'a folder that cannot be read is said')
FS.findFiles = findFiles

local explored
Engine = { Platform = { exploreFolder = function (path) explored = path end } }
call('openLocalResults')
check(explored == '/' .. DIR .. '/' and notice() == 'Your results copies: C:/user/' .. DIR, 'the folder opens, and is named')

call('openResultsFolder', '')
check(notice() == 'The server did not report where its results are kept', 'a server that names no folder')
call('openResultsFolder', '/srv/results')
check(notice() == 'Results are on the server at: /srv/results', 'the server\'s folder is shown')

-- ---------------------------------------------------------------------------
-- 3. A refused car
-- ---------------------------------------------------------------------------
local current, deleted = 0, 0
car.veh.delete = function () deleted = deleted + 1 end
core_vehicles = { removeCurrent = function () current = current + 1 end }
local function refuse(remove)
  car.hooks, logged = {}, {}
  car.handlers['RM_VehicleRejected']({ message = 'Not on the list', detail = 'etk800', remove = remove })
end
refuse(false)
check(current == 0 and deleted == 0 and notice() == 'Not on the list', 'a warning alone deletes nothing')
refuse(true)
check(current == 1 and deleted == 0, 'our own car goes by the game\'s own remove')
core_vehicles.removeCurrent = function () error('no') end
refuse(true)
check(deleted == 1, 'or by itself, when that fails')
core_vehicles = nil
refuse(true)
check(deleted == 2, 'or is not there')
do
  local realBe, realPlayer, realAll = be, getPlayerVehicle, getAllVehicles
  be, getPlayerVehicle = { getPlayerVehicle = function () end }, function () end
  getAllVehicles = function () return {} end
  refuse(true)
  check(deleted == 2 and table.concat(logged, ' '):find('CAR NOT DELETED', 1, true) ~= nil, 'with no car, the log says so')
  be, getPlayerVehicle, getAllVehicles = realBe, realPlayer, realAll
end

done()
