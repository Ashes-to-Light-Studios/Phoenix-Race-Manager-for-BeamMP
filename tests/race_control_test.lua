-- Headless test for RACE CONTROL (/control) in lua/ge/extensions/raceManager/feed.lua:
-- the admin's race-night buttons on a page for a second screen or a phone.
--
-- It can run the race, so what matters is what it refuses:
--
--   * Off as shipped, and 404 while off.
--   * Its own key, never the style key, and the style key never works here.
--   * Each action is a NAME on a fixed list, calling the extension function the
--     panel's own button calls. Anything else is refused and nothing is called.
--   * The admin actions need this game logged in as an admin; the camera does not.
--   * Writes only from the feed's own pages (Origin), the wrong-key lockout.
--
-- A fake LuaSocket stands in for the network, as in feed_test.
--
-- Run from the repo root: lua5.3 tests/race_control_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- A JSON object reader for the answers: simple objects only, null is nil.
local function readJson(text)
  if type(text) ~= 'string' or text:sub(1, 1) ~= '{' then return nil end
  local body = text:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
  local f = load('return ' .. body, 'json', 't', {})
  local ok, v = pcall(f or function () end)
  return ok and v or nil
end

-- ===========================================================================
-- A fake LuaSocket
-- ===========================================================================
local fake = { servers = {}, pending = {} }
local function newClient(chunks)
  local c = { inq = chunks or {}, out = {}, peerClosed = false }
  function c:settimeout() end
  function c:setoption() return 1 end
  function c:receive(n)
    if #self.inq > 0 then
      local chunk = table.remove(self.inq, 1)
      if #chunk > n then
        table.insert(self.inq, 1, chunk:sub(n + 1))
        return chunk:sub(1, n)
      end
      if #chunk == n then return chunk end
      return nil, 'timeout', chunk
    end
    if self.peerClosed then return nil, 'closed', '' end
    return nil, 'timeout', ''
  end
  function c:send(data, i)
    i = i or 1
    if self.peerClosed then return nil, 'closed', i - 1 end
    self.out[#self.out + 1] = data:sub(i)
    return #data
  end
  function c:close() end
  function c:output() return table.concat(self.out) end
  return c
end
local function newServer()
  local s = { closed = false }
  function s:setoption() return 1 end
  function s:bind(host, port) self.host, self.port = host, port; return 1 end
  function s:listen() return 1 end
  function s:settimeout() end
  function s:accept()
    local c = table.remove(fake.pending, 1)
    if c then return c end
    return nil, 'timeout'
  end
  function s:close() self.closed = true end
  return s
end
package.preload.socket = function ()
  return {
    tcp = function () local s = newServer(); fake.servers[#fake.servers + 1] = s; return s end,
    udp = function ()
      return { setpeername = function () return 1 end,
        getsockname = function () return '192.168.1.50', 50000 end, close = function () end }
    end,
  }
end

-- ===========================================================================
-- BeamNG stubs, and the extension's side
-- ===========================================================================
jit = { os = 'Windows' }
local files = {}
jsonReadFile = function (path) return files[path] end
jsonWriteFile = function (path, data) files[path] = data; return true end
local statusPushes, copyPushes = {}, {}
guihooks = { trigger = function (name, data)
  if name == 'RaceManagerFeed' then statusPushes[#statusPushes + 1] = data end
  if name == 'RaceManagerFeedCopy' then copyPushes[#copyPushes + 1] = data end
end }
log = function () end
local clipboard = nil
setClipboard = function (s) clipboard = s end
FS = { fileExists = function () return true end }
readFile = function (path)
  if path:find('control.html', 1, true) then return '<!doctype html><title>PRM race control</title>' end
  return '<!doctype html><title>page</title>'
end
jsonDecode = function (text)
  local v = readJson(text)
  if v == nil then error('not JSON') end
  return v
end

-- The extension's functions, recorded.
local calls = {}
local ext = {}
for _, name in ipairs({ 'startQualifying', 'generateGrid', 'startCountdown', 'startRace',
  'readyAll', 'setFlag', 'caution', 'restart', 'cancelRestart', 'endRace', 'restartFromGrid',
  'resetLeaderboard', 'spectateDriver', 'readyDriver', 'placeDriver', 'addDriver',
  'setDriverGridSlot', 'steward', 'loadLayout', 'setRaceLimits', 'setQualiLimits', 'setGridMode',
  'setReadyCheck', 'setPaceLap', 'setLuckyDog', 'setLapsBack', 'setBlueFlags', 'adjustLaps', 'setCautionMode', 'setBlackFlag',
  'setHeatDraw', 'drawHeats', 'setHeatCurrent', 'stewardLap', 'stewardTime', 'reviewOp' }) do
  ext[name] = function (...)
    calls[#calls + 1] = { fn = name, arg = (...), args = { n = select('#', ...), ... } }
  end
end
local login = { admin = false, role = nil }

package.path = 'lua/ge/extensions/?.lua;' .. package.path
local feed = dofile('lua/ge/extensions/raceManager/feed.lua')
feed.init({ build = '9.9.9', ext = ext,
  isAdmin = function () return login.admin end, role = function () return login.role end })
local S = feed.feedDebug()
local function lastStatus() return statusPushes[#statusPushes] end
local function pump(n) for _ = 1, n or 1 do feed.feedUpdate(0.05) end end

local function parseResponse(raw)
  local headEnd = raw:find('\r\n\r\n', 1, true)
  if not headEnd then return { raw = raw } end
  local head = raw:sub(1, headEnd - 1)
  local r = { raw = raw, body = raw:sub(headEnd + 4), headers = {} }
  r.code = tonumber(head:match('^HTTP/1%.1 (%d+)'))
  for k, v in head:gmatch('\r\n([^:\r\n]+):%s*([^\r\n]*)') do r.headers[k:lower()] = v end
  r.json = readJson(r.body)
  return r
end
local function request(method, path, body, headers, hostHeader)
  local h = { string.format('%s %s HTTP/1.1', method, path), 'Host: ' .. (hostHeader or '127.0.0.1:8128') }
  for _, kv in ipairs(headers or {}) do h[#h + 1] = kv end
  if body then h[#h + 1] = 'Content-Length: ' .. #body end
  local c = newClient({ table.concat(h, '\r\n') .. '\r\n\r\n' .. (body or '') })
  fake.pending[#fake.pending + 1] = c
  pump(8)
  c.peerClosed = true
  pump(2)
  return parseResponse(c:output())
end
local KEY = nil
local function act(body, key, extraHeaders)
  local h = { 'X-PRM-Key: ' .. (key or KEY or ''), 'Content-Type: application/json' }
  for _, x in ipairs(extraHeaders or {}) do h[#h + 1] = x end
  return request('POST', '/control', body, h)
end
local function state(key)
  return request('GET', '/control.json', nil, { 'X-PRM-Key: ' .. (key or KEY or '') })
end
local function callsTo(fn)
  local n, last = 0, nil
  for _, c in ipairs(calls) do if c.fn == fn then n, last = n + 1, c.arg end end
  return n, last
end

-- ===========================================================================
-- 1. Off as shipped
-- ===========================================================================
feed.feedSet(true, nil, nil)
check(lastStatus().running, 'the feed is on')
check(lastStatus().control == false, 'race control is off as shipped')
check(lastStatus().urls.control == nil, 'and the panel gets no link')
local r = request('GET', '/control')
check(r.code == 404, 'off: the page is not served')
r = act('{"action":"generateGrid"}', 'aaaaaaaaaaaaaaaaaaaa')
check(r.code == 404 and #calls == 0, 'off: an action is refused and nothing runs')

-- ===========================================================================
-- 2. On: its own key, a link, the page
-- ===========================================================================
feed.feedSetControl(true)
local saved = files['settings/raceManager/feed.json']
KEY = saved.controlKey
check(saved.control == true, 'the setting is kept')
check(type(KEY) == 'string' and #KEY == 20 and KEY:match('^[a-z0-9]+$') ~= nil,
  'a 20-character race control key is made')
check(KEY ~= saved.styleKey, 'and it is not the style key')
check(lastStatus().urls.control == 'http://127.0.0.1:8128/control#key=' .. KEY,
  'the panel gets the link, the key in its fragment')
check(lastStatus().urls.lanControl == nil, 'no network link while the feed is this PC only')

r = request('GET', '/control')
check(r.code == 200 and r.body:find('PRM race control', 1, true) ~= nil, 'the page is served')
check((r.headers['content-security-policy'] or ''):find("frame-ancestors 'none'", 1, true) ~= nil
  and r.headers['x-frame-options'] == 'DENY', 'and no other site may frame it')

-- ===========================================================================
-- 3. The key
-- ===========================================================================
r = request('GET', '/control.json')
check(r.code == 403, 'the state needs the key')
r = state('bbbbbbbbbbbbbbbbbbbb')
check(r.code == 403, 'a wrong key is refused')
r = state(saved.styleKey)
check(r.code == 403, 'the style key is not the race control key')
r = act('{"action":"generateGrid"}', saved.styleKey)
check(r.code == 403 and #calls == 0, 'and acts on nothing')
r = request('POST', '/style.json', '{}', { 'X-PRM-Key: ' .. KEY })
check(r.code == 403, 'the race control key does not write the style either')
r = state()
check(r.code == 200 and r.json and r.json.admin == false, 'the right key reads the state')

-- ===========================================================================
-- 4. Admin actions need the login
-- ===========================================================================
r = act('{"action":"generateGrid"}')
check(r.code == 403 and (r.json and r.json.error or ''):find('not logged in', 1, true) ~= nil,
  'not logged in: an admin action is refused, and says why')
check(#calls == 0, 'and nothing runs')
r = act('{"action":"watch","id":3}')
check(r.code == 200 and callsTo('spectateDriver') == 1, 'the camera needs no login')
check(select(2, callsTo('spectateDriver')) == 3, 'and goes to the driver asked for')

login.admin, login.role = true, 'moderator'
-- Every action on the list, by its name, calls the panel's own function.
local LIST = {
  { 'startQualifying', 'startQualifying' }, { 'generateGrid', 'generateGrid' },
  { 'startCountdown', 'startCountdown' }, { 'startRace', 'startRace' },
  { 'readyAll', 'readyAll' }, { 'caution', 'caution' }, { 'restart', 'restart' },
  { 'cancelRestart', 'cancelRestart' }, { 'endSession', 'endRace' },
  { 'restartFromGrid', 'restartFromGrid' }, { 'resetSession', 'resetLeaderboard' },
}
for _, pair in ipairs(LIST) do
  local before = callsTo(pair[2])
  r = act('{"action":"' .. pair[1] .. '"}')
  check(r.code == 200 and r.json and r.json.ok == true and callsTo(pair[2]) == before + 1,
    pair[1] .. ' calls ' .. pair[2])
end
r = act('{"action":"flag","flag":"red"}')
check(r.code == 200 and select(2, callsTo('setFlag')) == 'red', 'flag red calls setFlag("red")')

-- ===========================================================================
-- 5. What is refused
-- ===========================================================================
local n0 = #calls
r = act('{"action":"flag","flag":"purple"}')
check(r.code == 400, 'a flag that is not green, yellow or red is refused')
r = act('{"action":"flag"}')
check(r.code == 400, 'and a flag action with none')
r = act('{"action":"watch","id":"x"}')
check(r.code == 400, 'a camera action with no driver id is refused')
r = act('{"action":"watch","id":2.5}')
check(r.code == 400, 'and one with a fractional id')
r = act('{"action":"extensions.unload(\\"raceManager\\")"}')
check(r.code == 400, 'Lua for an action name is just an unknown name')
r = act('{"action":"setNametags"}')
check(r.code == 400, 'an extension function off the list is refused')
r = act('{"nothing":1}')
check(r.code == 400, 'a body with no action is refused')
r = act('not json')
check(r.code == 400, 'a body that is not JSON is refused')
check(#calls == n0, 'and none of them called anything')

r = act('{"action":"' .. string.rep('a', 600) .. '"}')
check(r.code == 413, 'a body over 512 bytes is refused before it is read')
r = act('{"action":"generateGrid"}', nil, { 'Origin: http://evil.example' })
check(r.code == 403 and #calls == n0, 'a write from another site\'s page is refused')
r = act('{"action":"generateGrid"}', nil, { 'Origin: http://127.0.0.1:8128' })
check(r.code == 200, 'and one from this feed\'s own page is taken')

-- ===========================================================================
-- 5b. One driver, and the rules: checked values, in the panel's call order
-- ===========================================================================
local function argsOf(fn)
  local last = nil
  for _, c in ipairs(calls) do if c.fn == fn then last = c.args end end
  return last
end
-- want: the values, and n, the call's argument count.
local function same(a, want)
  if not a or a.n ~= want.n then return false end
  for i = 1, a.n do if a[i] ~= want[i] then return false end end
  return true
end
local function sends(body, fn, want, msg)
  local r2 = act(body)
  check(r2.code == 200 and same(argsOf(fn), want), msg)
end
local function refused(body, msg)
  local before = #calls
  local r2 = act(body)
  check(r2.code == 400 and #calls == before, msg)
end
sends('{"action":"readyDriver","id":5}', 'readyDriver', { 5, n = 1 }, 'readyDriver places a called driver')
sends('{"action":"placeDriver","id":6}', 'placeDriver', { 6, n = 1 }, 'placeDriver puts a left-off driver on the grid')
sends('{"action":"addDriver","id":2,"on":true}', 'addDriver', { 2, true, n = 2 }, 'addDriver adds')
sends('{"action":"addDriver","id":2,"on":false}', 'addDriver', { 2, false, n = 2 }, 'and takes an Add back')
refused('{"action":"addDriver","id":2,"on":"yes"}', 'an Add that is not true or false is refused')
sends('{"action":"gridSlot","id":1,"slot":3}', 'setDriverGridSlot', { 1, 3, n = 2 }, 'gridSlot pins a slot')
refused('{"action":"gridSlot","id":1,"slot":0}', 'slot 0 is refused')
sends('{"action":"steward","id":4,"what":"black","seconds":10,"reason":"Contact"}', 'steward',
  { 4, 'black', 10, 'Contact', n = 5 }, 'steward raises a black flag with seconds and a reason')
sends('{"action":"steward","id":4,"what":"dq"}', 'steward',
  { 4, 'dq', nil, nil, n = 5 }, 'and disqualifies, the seconds and reason left as nil')
sends('{"action":"steward","id":4,"what":"reinstate","report":7}', 'steward',
  { 4, 'reinstate', nil, nil, 7, n = 5 }, 'and reinstates after the race, naming the report it settles')
sends('{"action":"stewardTime","id":4,"seconds":-5,"report":2}', 'stewardTime', { 4, -5, nil, 2, n = 4 },
  'as a time penalty can')
sends('{"action":"stewardLap","id":4,"laps":1,"reason":"Blocked","report":2}', 'stewardLap',
  { 4, 1, 'Blocked', 2, n = 4 }, 'and a lap')
refused('{"action":"stewardTime","id":4,"seconds":5,"report":"2x"}', 'a report that is not a number is refused')
sends('{"action":"review","op":"final"}', 'reviewOp', { 'final', nil, n = 2 }, 'review makes the results final')
sends('{"action":"review","op":"undo","n":3}', 'reviewOp', { 'undo', 3, n = 2 }, 'and takes a ruling back')
refused('{"action":"review","op":"delete","n":3}', 'an operation off the four is refused')
refused('{"action":"steward","id":4,"what":"shoot"}', 'a steward action off the four is refused')
refused('{"action":"steward","id":4,"what":"black","seconds":500}', 'and seconds over 120')
refused('{"action":"steward","id":4,"what":"black","reason":"a\\nb"}', 'and a reason with a control character')
refused('{"action":"steward","id":4,"what":"black","reason":"' .. string.rep('x', 41) .. '"}',
  'and a reason over 40 characters')
sends('{"action":"raceLimits","laps":10,"seconds":0,"mode":"laps"}', 'setRaceLimits',
  { 10, 0, 'laps', n = 3 }, 'raceLimits sets the race length')
refused('{"action":"raceLimits","laps":2.5,"seconds":0,"mode":"laps"}', 'a fractional lap count is refused')
refused('{"action":"raceLimits","laps":10,"seconds":0,"mode":"forever"}', 'and a mode off the three')
sends('{"action":"qualiLimits","laps":0,"seconds":600}', 'setQualiLimits', { 0, 600, n = 2 },
  'qualiLimits sets qualifying')
sends('{"action":"gridMode","mode":"reverse"}', 'setGridMode', { 'reverse', n = 1 }, 'gridMode sets the order')
refused('{"action":"gridMode","mode":"bogus"}', 'a grid mode off the list is refused')
sends('{"action":"readyCheck","on":false}', 'setReadyCheck', { false, n = 1 }, 'readyCheck')
sends('{"action":"paceLap","on":true}', 'setPaceLap', { true, n = 1 }, 'paceLap')
sends('{"action":"luckyDog","on":true}', 'setLuckyDog', { true, n = 1 }, 'luckyDog')
sends('{"action":"blueFlags","on":false}', 'setBlueFlags', { false, n = 1 }, 'blueFlags')
sends('{"action":"adjustLaps","laps":-1}', 'adjustLaps', { -1, n = 1 }, 'adjustLaps takes a lap off')
refused('{"action":"adjustLaps","laps":5}', 'and refuses more than one at a time')
sends('{"action":"lapsBack","on":false}', 'setLapsBack', { false, n = 1 }, 'lapsBack')
sends('{"action":"cautionMode","mode":"call"}', 'setCautionMode', { 'call', n = 1 }, 'cautionMode')
sends('{"action":"blackFlagRule","seconds":15,"laps":3}', 'setBlackFlag', { 15, 3, n = 2 },
  'blackFlagRule sets the black flag rule')
sends('{"action":"heatDraw","mode":"random"}', 'setHeatDraw', { 'random', n = 1 }, 'heatDraw')
sends('{"action":"drawHeats"}', 'drawHeats', { n = 0 }, 'drawHeats')
sends('{"action":"heatCurrent","heat":2}', 'setHeatCurrent', { 2, n = 1 }, 'heatCurrent')

-- A layout by a name the game was sent, spelled as the list spells it.
refused('{"action":"loadLayout","name":"Oval"}', 'no layout list yet: a load is refused')
feed.feedLayouts({ map = 'gridmap_v2', layouts = { { name = 'Oval' }, { name = 'Figure 8' } } })
sends('{"action":"loadLayout","name":"oval"}', 'loadLayout', { 'Oval', n = 1 },
  'loadLayout loads a layout on the list')
refused('{"action":"loadLayout","name":"Nope"}', 'and a name off the list is refused')

login.admin = false
local before = #calls
r = act('{"action":"steward","id":4,"what":"dq"}')
check(r.code == 403 and #calls == before, 'logged out: a driver action is refused')
r = act('{"action":"raceLimits","laps":10,"seconds":0,"mode":"laps"}')
check(r.code == 403 and #calls == before, 'and a rule')
r = act('{"action":"review","op":"final"}')
check(r.code == 403 and #calls == before, 'and making results final')
login.admin = true

-- An upload in progress does not hold an action up.
S.writing = { busy = true }
r = act('{"action":"readyAll"}')
check(r.code == 200, 'an action is not queued behind an upload')
S.writing = nil

-- ===========================================================================
-- 6. The state the page draws its buttons from
-- ===========================================================================
feed.feedState({ phase = 'grid', sessionKind = 'race', flag = 'green', paceLap = true,
  pointToPoint = false, readyCheck = true, pacing = false, caution = false,
  youAreAdmin = true, resultsPath = 'C:/secret',
  drivers = { { id = 1, status = 'gridded' }, { id = 2, status = 'called' },
    { id = 3, status = 'gridded' }, { id = 4, status = 'waiting' } } })
r = state()
local st = r.json or {}
check(st.admin == true and st.role == 'moderator', 'the state says who this game is logged in as')
check(st.phase == 'grid' and st.kind == 'race' and st.flag == 'green', 'and the phase, kind and flag')
check(st.paceLap == true and st.readyCheck == true, 'and what picks the start button')
check(st.ready == 2 and st.readyTotal == 3, 'and who is ready on the grid')
check(r.body:find('secret', 1, true) == nil and r.body:find('resultsPath', 1, true) == nil,
  'nothing else from the update is passed on')
check(st.connected == true, 'and that the game is on a server')

-- Logged in: the drivers' race control fields, the passes, the rules, the layouts.
feed.feedState({ phase = 'racing', sessionKind = 'race', flag = 'green', youAreAdmin = true,
  totalLaps = 12, raceMode = 'endurance', raceTimeLimit = 1800, gridMode = 'custom',
  luckyDog = true, cautionMode = 'call', heatCount = 2, heatsDrawn = true, heatCurrent = 1,
  bf = { seconds = 5, laps = 2, stalls = 4 }, layoutName = 'Oval', resultsPath = 'C:/secret',
  cautionPasses = { { passer = 'Ann', passed = 'Bo', lap = 3, restored = false } },
  drivers = { { id = 1, name = 'ann77', alias = 'Ann', status = 'racing', blackFlag = 5,
    blackWhy = 'Contact', ip = '10.0.0.9' },
    { id = 2, name = 'Bo', status = 'waiting', unlisted = true, noCar = true } } })
r = state()
st = r.json or {}
local d1 = st.drivers and st.drivers[1] or {}
check(d1.id == 1 and d1.name == 'Ann' and d1.status == 'racing' and d1.blackFlag == 5
  and d1.blackWhy == 'Contact', 'a driver row carries the display name and the black flag')
check(st.drivers and st.drivers[2] and st.drivers[2].unlisted == true and st.drivers[2].noCar == true,
  'and who is not in the field and why')
check(r.body:find('10.0.0.9', 1, true) == nil and r.body:find('ann77', 1, true) == nil,
  'and nothing off the driver keys')
check(st.passes and st.passes[1] and st.passes[1].passer == 'Ann' and st.passes[1].restored == false,
  'the passes under caution')
local ru = st.rules or {}
check(ru.totalLaps == 12 and ru.raceMode == 'endurance' and ru.raceTimeLimit == 1800
  and ru.gridMode == 'custom' and ru.luckyDog == true and ru.cautionMode == 'call'
  and ru.bfSeconds == 5 and ru.bfStalls == 4 and ru.heatCount == 2 and ru.heatCurrent == 1,
  'the rules between sessions')
check(st.layout == 'Oval' and st.layouts and st.layouts[1] == 'Oval' and st.layouts[2] == 'Figure 8',
  'the loaded layout and the list')
check(r.body:find('secret', 1, true) == nil, 'still nothing else from the update')

-- After the race: what the server sends race control (RM_Review), as the page needs it.
check(st.review == nil, 'no finished race and no reports: none of it')
feed.feedReview({ minutes = 0, reports = true })
check(readJson(state().body).review == nil, 'nor with reports on and none made')
feed.feedReview({ minutes = 10, reports = true, state = 'provisional', left = 90, most = 3,
  drivers = { { pid = 1, name = 'Ann', place = 1, status = 'finished', pen = 5, laps = 3, ip = '10.0.0.9' },
    { pid = 0, name = 'Bo', place = 2, status = 'dsq', pen = 0, laps = 2, reason = 'x' } },
  rulings = { { n = 4, name = 'Bo', what = 'disqualified: Contact', by = 'Race' } },
  list = { { n = 2, by = 'Ann', pid = 0, name = 'Bo', lap = 2, note = 'Spun me', state = 'open', secret = 'y' } } })
r = state()
local rv = (r.json or {}).review or {}
check(rv.state == 'provisional' and rv.left >= 88 and rv.left <= 90 and rv.most == 3, 'the time left counts down')
check(rv.drivers and rv.drivers[1].id == 1 and rv.drivers[1].penaltySeconds == 5 and rv.drivers[1].laps == 3
  and rv.drivers[2].id == 0 and rv.drivers[2].status == 'dsq', 'the finished race\'s drivers, the first player\'s id 0 too')
check(rv.rulings and rv.rulings[1].n == 4 and rv.rulings[1].what == 'disqualified: Contact', 'the rulings')
check(rv.reports and rv.reports[1].n == 2 and rv.reports[1].id == 0 and rv.reports[1].note == 'Spun me'
  and rv.reports[1].by == 'Ann', 'and the reports')
check(r.body:find('10.0.0.9', 1, true) == nil and r.body:find('secret', 1, true) == nil, 'and nothing off their keys')
login.admin = false
r = state()
check(r.code == 200 and r.body:find('"drivers"', 1, true) == nil and r.body:find('"rules"', 1, true) == nil
  and r.body:find('Spun me', 1, true) == nil, 'logged out: no driver rows, no rules and no reports')
login.admin = true
-- The server says the time left once, not every second.
local realTime = os.time
os.time = function (t) return t and realTime(t) or realTime() + 30 end
rv = (state().json or {}).review or {}
os.time = realTime
check(rv.left and rv.left >= 58 and rv.left <= 60, 'thirty seconds on there are thirty fewer (got ' .. tostring(rv.left) .. ')')
feed.feedOffline()
check((state().json or {}).review == nil, 'off the server the race is no longer there to rule on')

-- ===========================================================================
-- 7. A new key, off and on, the network link, the copy
-- ===========================================================================
local old = KEY
feed.feedNewControlKey()
KEY = files['settings/raceManager/feed.json'].controlKey
check(KEY ~= old and #KEY == 20, 'New key makes a new key')
check(state(old).code == 403 and state().code == 200, 'the old link stops working, the new one works')
check(files['settings/raceManager/feed.json'].styleKey == saved.styleKey, 'the style key is untouched')

feed.feedSetControl(false)
check(request('GET', '/control').code == 404 and lastStatus().urls.control == nil,
  'turned off, the page goes and the panel loses the link')
feed.feedSetControl(true)
check(files['settings/raceManager/feed.json'].controlKey == KEY, 'turned on again, the same key')

feed.feedSet(nil, nil, true)
check(lastStatus().urls.lanControl == 'http://192.168.1.50:8128/control#key=' .. KEY,
  'with the network allowed, the panel gets the network link')
feed.feedCopyControl(true)
check(clipboard == lastStatus().urls.lanControl, 'Copy network link copies it')
check(copyPushes[#copyPushes].copied == true and copyPushes[#copyPushes].what == 'control',
  'and the panel hears it was race control\'s link')
feed.feedCopyControl(false)
check(clipboard == lastStatus().urls.control, 'Copy link copies this PC\'s')

-- ===========================================================================
-- 8. The lockout
-- ===========================================================================
for _ = 1, 10 do state('cccccccccccccccccccc') end
check(state().code == 429, 'ten wrong keys shut race control for a minute')
check(act('{"action":"readyAll"}').code == 429, 'actions too')
for _ = 1, 61 * 20 do feed.feedUpdate(0.05) end
check(state().code == 200, 'and it opens again after the minute')

-- ===========================================================================
-- 9. Settings from disk: on without a key is off
-- ===========================================================================
feed.feedStop('unload')
files['settings/raceManager/feed.json'] = { on = true, port = 8128, control = true }
local feed2 = dofile('lua/ge/extensions/raceManager/feed.lua')
feed2.init({ build = '9.9.9', ext = ext, isAdmin = function () return true end })
feed2.feedStatus()
check(lastStatus().control == false, 'a saved "on" with no key reads as off')
feed2.feedStop('unload')

-- ===========================================================================
-- 10. The wiring: the extension, the page, the panel, the docs
-- ===========================================================================
local function slurp(p)
  local f = assert(io.open(p, 'r'))
  local s = f:read('*a')
  f:close()
  return s
end
local ext_src = slurp('lua/ge/extensions/raceManager.lua')
for _, pair in ipairs(LIST) do
  check(ext_src:find('function M%.' .. pair[2] .. '%(') ~= nil, 'the extension has M.' .. pair[2])
end
check(ext_src:find('function M%.setFlag%(') and ext_src:find('function M%.spectateDriver%('),
  'and M.setFlag and M.spectateDriver')
for _, name in ipairs({ 'feedSetControl', 'feedNewControlKey', 'feedCopyControl' }) do
  check(ext_src:find("'" .. name .. "'", 1, true) ~= nil, 'the extension exports ' .. name)
end
check(ext_src:find('ext = M,', 1, true) ~= nil, 'and hands the feed its functions')
-- Every function the action list names is the extension's own.
local feed_src = slurp('lua/ge/extensions/raceManager/feed.lua')
local named = 0
for fn in feed_src:match('Ctl%.ACTIONS = (%b{})'):gmatch("fn = '([%w_]+)'") do
  named = named + 1
  check(ext_src:find('function M%.' .. fn .. '%(') ~= nil, 'the extension has M.' .. fn .. ' for race control')
end
check(named >= 30, 'the action list was read (' .. named .. ' functions)')
check(ext_src:find("'feedLayouts'", 1, true) ~= nil and ext_src:find('M.feedLayouts(data)', 1, true) ~= nil,
  'the layout list reaches race control')

local page = slurp('ui/modules/apps/RaceManager/control.html')
check(page:find('innerHTML', 1, true) == nil, 'the page never writes HTML from data')
check(page:find("'X-PRM-Key': KEY", 1, true) ~= nil, 'the page sends its key in the header')
check(page:find("fetch('/control'", 1, true) ~= nil, 'and posts to /control alone')
for _, name in ipairs({ 'startQualifying', 'generateGrid', 'startCountdown', 'startRace',
  'readyAll', 'caution', 'restart', 'cancelRestart', 'endSession', 'restartFromGrid',
  'resetSession', 'watch', 'readyDriver', 'placeDriver', 'addDriver', 'steward', 'gridSlot',
  'loadLayout', 'raceLimits', 'qualiLimits', 'gridMode', 'readyCheck', 'paceLap', 'luckyDog',
  'lapsBack', 'blueFlags', 'adjustLaps', 'cautionMode', 'blackFlagRule', 'heatDraw', 'drawHeats', 'heatCurrent',
  'review' }) do
  check(page:find("'" .. name .. "'", 1, true) ~= nil, 'the page has a button for ' .. name)
end
check(page:find("action: 'flag'", 1, true) ~= nil, 'and the flags')

local js = slurp('ui/modules/apps/RaceManager/app.js')
for _, call in ipairs({ 'raceManager.feedSetControl(', 'raceManager.feedCopyControl(',
  'raceManager.feedNewControlKey()' }) do
  check(js:find(call, 1, true) ~= nil, 'the panel calls ' .. call)
end
local doc = slurp('docs/REFERENCE.md')
check(doc:find('### Race control page', 1, true) ~= nil, 'REFERENCE documents the race control page')
local wf = slurp('.github/workflows/package.yml')
check(wf:find('ui/modules/apps/RaceManager/control.html', 1, true) ~= nil,
  'the release check requires the page in the package')

print(string.format('race_control_test: %d checks, %d failures', checks, fails))
os.exit(fails == 0 and 0 or 1)
