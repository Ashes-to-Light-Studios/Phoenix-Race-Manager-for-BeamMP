local check, done = dofile('tests/lib/check.lua')('traffic_index_test')
local R = dofile('lua/vehicle/extensions/raceManager/racer.lua')
-- A figure eight, including a tie at the crossing and negative cell edges.
local flat = {}
for i = 0, 239 do
  local t = math.pi * i / 120
  for _, v in ipairs({ 96 * math.sin(t), 50 * math.sin(2 * t), 0, 5, 5 }) do flat[#flat + 1] = v end
end
for _, closed in ipairs({ true, false }) do
  local L = R.newLine(flat, closed)
  for x = -128, 128, 8 do
    for y = -96, 96, 8 do
      local i, t, off, d = R.locate(L, x, y)
      local j, u, side, dist = R.locateTraffic(L, x, y)
      check((d >= 25 and dist >= 25) or (i == j and t == u and off == side and d == dist), 'projection at ' .. x .. ',' .. y)
    end
  end
  check(type(L.grid) == 'table', 'normal line uses index')
end
local L = R.newLine({ 0,0,0,5,5, 500,0,0,5,5, 500,500,0,5,5 }, false)
local i, t = R.locateTraffic(L, 400, 1)
check(i == 1 and t == 400 and L.grid == false, 'long segment fallback')
done()
