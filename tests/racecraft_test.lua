local check, done = dofile('tests/lib/check.lua')('racecraft_test')
local R = dofile('lua/vehicle/extensions/raceManager/racer.lua')
local flat = {}
for i = 0, 90 do
  for _, x in ipairs({i*5,0,0,6,6}) do flat[#flat+1] = x end
end
local function driver(style)
  local d = R.newDriver({ style = style })
  R.setLine(d, R.newLine(flat, false))
  for i=1,d.line.n do d.line.v[i] = 20 end
  d.i, d.go = 21, true
  return d
end
local function car(id, s, v, off)
  return { id=id, s=s, off=off or 0, length=4.5, width=1.9, v=v }
end
local function tries(style, speed, off, rear, bend)
  local d = driver(style)
  local list = {car(2,115,speed,off),rear}
  if bend then for i=22,d.line.n do d.line.v[i] = 12 end end
  R.traffic(d, list, 100, 20)
  return d.side
end
check(tries(1,19.2) and not tries(2,19.2), 'aggressive takes a smaller opening than patient')
check(tries(3,18.6) and not tries(3,18.6,0,car(3,90,23)), 'defensive holds the line under pressure')
check(tries(4,18.6) and not tries(4,18.6,nil,nil,true), 'technical waits through braking')
check(tries(5,19,1) and not tries(5,19,0), 'opportunist uses a wide exit')
local function pass(d, squeeze, delay)
  R.traffic(d, {car(2,115,16)}, 100, 20)
  local side = d.side
  d.clock = d.clock + (delay and 6 or 1)
  R.traffic(d, {car(2,delay and 115 or 100,16,squeeze and 1.95 or 3)}, 100, 20)
  d.clock = d.clock + 1
  R.traffic(d, {car(2,90,16,3)}, 100, 20)
  return d.craft.zones[1], side
end
local d = driver(1)
local z, side = pass(d)
check(z[side] == 0.5, 'clear overlap followed by a pass rewards that side once')
d.clock = 12
R.traffic(d, {car(2,115,16,0.1)}, 100, 20)
check(d.side == side, 'previously successful side preferred')
local rookie = driver(6)
local rz, rs = pass(rookie)
check(rz[rs] == 0.25, 'rookie learns more slowly')
local tight = driver(1)
local tz, ts = pass(tight, true)
check(tz[ts] < 0 and tz.risk > 0 and tight.craft.rivals[2] > 0, 'tight side by side changes zone and rival confidence')
local delayed = driver(1)
local dz, ds = pass(delayed, false, true)
check(dz[ds] < 0, 'a pass taking too long costs confidence')
local brake = driver(1)
R.traffic(brake, {car(2,107,12)}, 100, 20)
check(brake.craft.zones[1].margin > 0, 'braking close adds following room')
for style=1,6 do
  local cautious = driver(style)
  cautious.calm = true
  R.traffic(cautious, {car(2,115,10)}, 100, 20)
  check(not cautious.side and not cautious.craft.attempt and cautious.cap, 'caution retains speed cap ' .. style)
end
check(not driver(0).craft, 'classic avoids adaptive work')
done()
