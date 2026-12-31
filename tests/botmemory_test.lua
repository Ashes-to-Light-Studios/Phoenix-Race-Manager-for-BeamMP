local check, done = dofile('tests/lib/check.lua')('botmemory_test')
local json = dofile('tests/lib/json.lua')
local now, replies, writes, saved = 10, {}, 0
os.time = function () return now end
MP = { TriggerClientEvent = function (pid, event, payload)
  replies[#replies+1] = { pid = pid, event = event, data = payload }
end }
Util = { JsonDecode = json, JsonEncode = function (t) return t end }
local host = { jsonStringify = function (t) return t end, DATA_DIR = 'memory-test', race = { phase = 'grid' }, ensureDir = function () end,
  writeFile = function (path, data)
    assert(path == 'memory-test/bot-learning-v1.json')
    saved, writes = data, writes + 1
    return true
  end }
local file
io.open = function ()
  if file then return { read = function () return file end, close = function () end } end
end
local M = dofile('server/RaceManager/botmemory.lua')
M.load(host)
local b = { name = 'AI Alder' }
local query = '{"key":"1-2-3-4","token":12}'
local update = '{"token":12,"values":[0.8,0.17,22,35,0.92,1]}'
M.receive(2, nil, query)
M.receive(2, b, 'invalid')
M.receive(2, b, query .. string.rep(' ',4096))
M.receive(2, b, '{"key":"bad","token":12}')
check(not b.memory, 'no profile from a bad lookup')
M.receive(2, b, query)
M.receive(2, b, (query:gsub('1%-2','5-6')))
check(b.memory == '1-2-3-4' and #replies == 0, 'cold start and one lookup per second')
M.receive(2, b, update)
M.flush()
check(writes == 0, 'no update before a timed lap')
b.credit = now + 5
M.receive(2, b, (update:gsub('12','13')))
M.receive(2, b, (update:gsub('0.92','1.1')))
M.receive(2, b, (update:gsub('0.17','"oops"')))
M.receive(2, b, (update:gsub('35','999999')))
M.flush()
check(writes == 0, 'stale token, boost, string or bad coordinates')
M.receive(2, b, update)
M.receive(2, b, (update:gsub('0.92','0.85')))
check(writes == 0 and not b.credit, 'one report per lap, deferred write')
M.flush()
M.flush()
check(writes == 1 and #saved == 1 and saved[1].values[5] == 0.92, 'single save')
local other = { name = 'AI Bexley' }
M.receive(3, other, query)
check(#replies == 0, 'cannot read another driver by key')
local moved = { name = b.name }
M.receive(9, moved, (query:gsub('12','41')))
check(#replies == 1 and replies[1].pid == 9 and replies[1].event == 'RM_BotMemory'
  and replies[1].data.token == 41 and replies[1].data.values[5] == 0.92, 'new PC receives its driver only')
now = now + 6
moved.credit = now - 1
M.receive(9, moved, (update:gsub('12','41')))
M.flush()
check(writes == 1, 'late update ignored')
host.race.phase = 'racing'
M.receive(9, moved, query)
check(#replies == 1, 'no lookup while racing')
host.race.phase = 'grid'
file = '[{"key":"1-2-3-4","name":"AI Alder","values":[0.7,0.2]}]'
M = dofile('server/RaceManager/botmemory.lua')
M.load(host)
M.receive(7, {name=b.name}, query)
check(#replies == 2 and replies[2].data.values[1] == 0.7, 'server restart restores valid data')
file = 'broken'
M.load(host)
M.receive(7, {name=b.name}, query)
check(#replies == 2, 'ignore bad file')
for i = 1, 270 do
  local driver = { name = 'driver' .. i }
  M.receive(i, driver, query)
  driver.credit = now + 5
  M.receive(i, driver, update)
end
M.flush()
check(#saved == 256 and saved[1].name == 'driver270' and saved[256].name == 'driver15', 'bounded newest first')
local function teach(name, vals)
  local car = { name=name }
  M.receive(3, car, query)
  car.credit = now + 5
  M.receive(3, car, '{"token":12,"values":[' .. vals .. ']}')
end
file, replies = nil, {}
M.load(host)
teach('a','0.80,0.17,22,35,0.70,1')
teach('b','0.82,0.18,23,34,0.82,0')
M.receive(4, {name='new'}, query)
check(#replies == 0, 'two drivers do not seed the field')
teach('c','0.79,0.16,120,100,0.80,0')
teach('outlier','1.90,0.45')
replies = {}
M.receive(4, {name='new'}, query)
local pooled = replies[1].data
check(pooled.pooled and #pooled.values == 6 and pooled.values[5] == 0.95 and pooled.values[6] == 0,
  'majority corner only, small penalty, no borrowed clean passes')
check(pooled.values[1] < 0.83 and pooled.values[2] < 0.2, 'robust grip and steering estimates')
M.receive(4, {name='a'}, query)
check(not replies[2].data.pooled and replies[2].data.values[5] == 0.70, 'own history wins')
M.receive(4, {name='new'}, (query:gsub('1%-2','3-4')))
check(#replies == 2, 'different course or car receives no field data')
done()
