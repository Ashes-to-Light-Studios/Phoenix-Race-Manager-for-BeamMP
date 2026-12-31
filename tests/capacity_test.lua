-- Simulate report expiry, a weak PC, and a busy grid without running a game.
local check, done = dofile('tests/lib/check.lua')('capacity_test')
local time = 100
os.time = function () return time end
local B = dofile('server/RaceManager/bots.lua')
local players, drivers, nextId = { [0] = 'Fast', 'Slow' }, {}, 2
local idle = true
MP = {
  GetBotDriver = function (pid) return drivers[pid] end,
  GetPlayerName = function (pid) return players[pid] end,
  TriggerClientEvent = function () end,
  AddBot = function (name, by)
    nextId = nextId + 1
    players[nextId], drivers[nextId] = name, by
    B.joined({ id = nextId, name = name })
  end,
  DropPlayer = function (id) B.left(id) players[id], drivers[id] = nil, nil end,
}
Util = { JsonEncode = function () return '{}' end, JsonDecode = dofile('tests/lib/json.lua') }
B.init({ onlinePlayers = function () return players end, idle = function () return idle end,
  isAuthed = function () return false end, jsonStringify = Util.JsonEncode, broadcast = function () end })
B.can = true
local function fast()
  local n = 0
  for _, by in pairs(drivers) do if by == 0 then n = n + 1 end end
  return n
end
B.apply(0, { share = true, auto = true, count = 12, spec = { model = 'covet' } })
check(fast() == 6, 'missing reports start equal')
local quick = '{"fps":95,"pace":1000,"p99":17,"active":13,"gpu":15,"bots":6}'
local slow = '{"fps":30,"pace":600,"p99":42,"active":13,"gpu":15,"bots":6}'
B.performance(1, '{}')
B.performance(1, quick:gsub('1000','99999'))
B.performance(3, quick)
check(#B.snapshot().hosts == 0, 'invalid and AI reports ignored')
-- A host may pause for a second every time another car is created.
for i = 1, 6 do
  time = time + 2
  B.performance(0, quick)
  B.performance(1, slow:gsub('"bots":6', '"bots":' .. i))
  B.sync()
end
check(fast() == 6, 'loading the field does not trigger reassignment')
idle = false
for i = 1, 4 do
  time = time + 2
  B.performance(0, quick)
  B.performance(1, slow)
  B.performance(1, quick)
  B.sync()
end
check(fast() == 6 and #B.snapshot().hosts == 2, 'measure during race without moving')
idle = true
B.sync() B.sync()
check(fast() >= 9 and #B.snapshot().drivers == 12, 'stronger host takes more')
local held = fast()
time = time + 11
B.sync()
check(#B.snapshot().hosts == 0 and fast() == held, 'stale reports expire and transfers cool down')
time = time + 11
B.sync() B.sync()
check(fast() == 6, 'equal fallback with stale data')
B.apply(0, { share = false })
check(fast() == 6 and not B.snapshot().auto, 'moves wait for the next tick')
B.sync()
check(fast() == 12, 'manual override')
done()
