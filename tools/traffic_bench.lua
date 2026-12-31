-- From the repo root: lua tools/traffic_bench.lua
-- Replay a pack of 15 cars, measuring only the real nearby traffic lookup.
local R = dofile('lua/vehicle/extensions/raceManager/racer.lua')
local others
for i = 1, 100 do
  local name, value = debug.getupvalue(R.updateGFX, i)
  if name == 'others' then others = value break end
end
assert(others)
local vehicles = {}
objectId = 1
mapmgr = { getObjects = function () return vehicles end }
obj = {
  getCenterPosition = function () return vehicles[1] end,
  getObjectCenterPosition = function (_, id) return vehicles[id] end,
  getObjectInitialWidth = function () return 2 end,
  getObjectInitialLength = function () return 5 end,
}
for id = 1, 15 do vehicles[id] = { z = 0, vel = { x = 20, y = 0 } } end
for _, n in ipairs({ 300, 1000, 2000 }) do
  local flat, r = {}, n * 3 / (2 * math.pi)
  for i = 1, n do
    local a = 2 * math.pi * i / n
    for _, v in ipairs({ r * math.cos(a), r * math.sin(a), 0, 5, 5 }) do flat[#flat + 1] = v end
  end
  local L = R.newLine(flat, true)
  local times, sum = {}, 0
  for rep = 1, 7 do
    collectgarbage()
    local start = os.clock()
    for frame = 1, 140 do
      for id, p in ipairs(vehicles) do
        local i = (frame + id * 2) % n + 1
        p.x, p.y = L.x[i], L.y[i]
      end
      local list = others(L)
      assert(#list == 14)
      for _, p in ipairs(list) do sum = sum + p.s + p.off + p.v end
    end
    times[rep] = (os.clock() - start) * 1000
  end
  table.sort(times)
  print(string.format('%d segments, 1960 projections, median %.2f ms, checksum %.5f', n, times[4], sum))
end
