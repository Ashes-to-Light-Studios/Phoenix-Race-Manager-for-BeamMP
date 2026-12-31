local check, done = dofile('tests/lib/check.lua')('experience_test')
local file = 'lua/ge/extensions/raceManager/experience.lua'
local db
jsonReadFile = function () return db end
jsonWriteFile = function (_, t) db = t return true end
local E = dofile(file)
local course = E.course('map', 'track', true, '1,2,3', '0')
local setup = { model = 'covet', setup = { part = 'a', tire = 'b' } }
local key = E.key(course, 'Alder', setup)
check(key == E.key(course, 'Alder', { setup = { tire = 'b', part = 'a' }, model = 'covet' }), 'setup order is stable')
check(key ~= E.key(course, 'Alder', { model = 'covet' }), 'different setup')
check(key ~= E.key(course, 'Bexley', setup), 'private driver experience')
check(course ~= E.course('map', 'track', true, '1,2,3', '15'), 'different recorded pace')
check(course ~= E.course('map2', 'track', true, '1,2,3', '0'), 'different level')
check(not E.save(key, { 'not a number', 0.2 }), 'bad sample ignored')
check(not E.save(key, { 1, 0.2, 1, 2, 1.5, 0 }), 'no boost from a corrupt record')
local R = dofile('lua/vehicle/extensions/raceManager/racer.lua')
local flat = {}
for i = 1, 90 do
  local a = i * math.pi / 45
  for _, x in ipairs({ 50 * math.cos(a), 50 * math.sin(a), 0, 6, 6 }) do flat[#flat+1] = x end
end
local message
objectId, controller = 17, {}
obj = { getInitialLength = function () return 4 end, getInitialWidth = function () return 2 end,
  queueGameEngineLua = function (_, code) message = code end }
R.follow(flat, {})
local d = R.driver()
d.i = 1
R.careful()
local p = d.spots[1]
check(p.f == 0.92, 'slower on a mistake')
local function pass(clean)
  for s = -17, 11, 2 do
    d.s = (p.s + s) % d.line.total
    R.observe(d, clean or s ~= -1)
  end
end
pass(false)
check(not p.clean, 'traffic breaks a clean pass')
pass(true)
check(p.clean == 1 and p.f == 0.92, 'first clean pass builds confidence')
d.grip, d.gain = 1.5, 0.24
R.report(42)
raceManager = { botLearned = function (vid, token, data)
  check(vid == 17 and token == 42, 'right vehicle and profile')
  check(E.save(key, data), 'writes numeric snapshot')
end }
assert(load(message))()
R.follow(flat, {})
local restored = dofile(file).read(key)
assert(load('return function(r) r.remember(' .. restored .. ') end'))()(R)
d = R.driver()
p = d.spots[1]
check(p.clean == 1 and p.f == 0.92 and d.gain == 0.24, 'restored on a fresh driver')
check(d.grip <= 0.72 * 1.15, 'old grip cannot overrule current conditions')
pass(true)
check(math.abs(p.f - 0.94) < 1e-6, 'second clean pass regains speed')
d.bumped = 1
R.careful()
check(math.abs(p.f - 0.94) < 1e-6, 'no penalty for a collision')
for i = 1, 6 do pass(true) end
check(#d.spots == 0, 'no faster than the original plan')
for i = 1, 110 do E.save(tostring(i), { 1, 0.17 }) end
check(#db == 96 and not E.read(key), 'least recently saved profiles evicted')
db = { { key = key, values = { 'bad', 0.1 } } }
check(not dofile(file).read(key), 'bad file contents ignored')
done()
