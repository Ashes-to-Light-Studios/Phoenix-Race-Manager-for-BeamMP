-- Headless test for THE GARAGE LIST's server half, where it says no: captures,
-- sets and files it cannot use, and what a plugin reload reads back.
-- Matching is in regulations_test, names in garage_name_test.
--
-- Run:  lua tests/garage_server_test.lua

local check, done = dofile('tests/lib/check.lua')('garage_server_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Alice' })

local said = {}
print = function (...) said[#said + 1] = table.concat({ ... }, ' ') end
local function inConsole(text)
  for i = #said, 1, -1 do
    if said[i]:find(text, 1, true) then return said[i] end
  end
end

-- A stored car is measured as text, so it has to encode to some.
Util.JsonEncode = function (t)
  if t.parts then return string.rep('x', t.bytes or 10) end
  return t
end

local function list() return S.last('RM_Garage').garage end
local function sets() return S.last('RM_Garage').garageSets end
local function answer() return S.last('RM_GarageResult', 0) or {} end
local function answered(text) return (answer().message or ''):find(text, 1, true) ~= nil end
local function capture(sig, more)
  S.sent = {}
  RM_onWhitelistVehicle(0, '{"model":"covet","label":"Covet"'
    .. (sig and ',"sig":"' .. sig .. '"' or '') .. (more or '') .. '}')
end
local function set(name, append)
  S.sent = {}
  RM_onLoadGarageSet(0, '{"name":"' .. name .. '"' .. (append and ',"append":true' or '') .. '}')
end
local function save(name) S.sent = {}; RM_onSaveGarageSet(0, '{"name":"' .. name .. '"}') end

S.boot()
RM_onLogin(0, '{"password":"phoenix"}'); RM_onSetReadyCheck(0, '{"on":false}')
RM_onPlayerJoin(0); RM_onPlayerJoin(1)

-- ---------------------------------------------------------------------------
-- 1. A capture it cannot use
-- ---------------------------------------------------------------------------
RM_onWhitelistVehicle(0, 'not json')
check(inConsole('undecodable payload') ~= nil, 'a payload it cannot read is dropped, and said so')
capture(nil)
check(answer().added == false and answered('still loading, try again'), 'no signature: asked to try again')
capture(string.rep('s', 4001))
check(answer().added == false and answered('too long to store (4001 bytes, limit 4000)'),
  'a signature over the limit is refused with both numbers')

-- An older client sends no parts half: it is the front of the signature.
capture('model=covet|parts=a|vars=1')
check(answer().added == true and #list() == 1, 'a capture is listed')
RM_onVehicleConfig(1, '{"model":"covet","sig":"model=covet|parts=a|vars=9","partsSig":"model=covet|parts=a"}')
RM_onSetGarageEnforce(0, '{"enabled":true}')
S.sent = {}
RM_onVehicleConfig(1, '{"model":"covet","sig":"model=covet|parts=a|vars=9","partsSig":"model=covet|parts=a"}')
check(S.last('RM_VehicleRejected', 1) == nil, 'and under Parts it covers another tune of those parts')
RM_onSetGarageEnforce(0, '{"enabled":false}')

-- ---------------------------------------------------------------------------
-- 2. Capturing a listed car again
-- ---------------------------------------------------------------------------
capture('model=covet|parts=a|vars=1')
check(answer().added == false and answered('already on the Garage List'), 'the same car again: already listed')
capture('model=covet|parts=a|vars=1', ',"pc":"vehicles/covet/one.pc"')
check(answered('Added the saved config path for "Covet"') and list()[1].spawn == true,
  'with a saved config: the entry gains its path')
capture('model=covet|parts=a|vars=1', ',"pc":"vehicles/covet/two.pc"')
check(answered('Updated the saved config path for "Covet"'), 'and is repointed to another')
capture('model=covet|parts=a|vars=1', ',"cfg":{"bytes":32001,"parts":{"a":"b"}}')
check(answer().added == false, 'a stored car over the limit adds nothing')
capture('model=covet|parts=a|vars=1', ',"cfg":{"bytes":900,"parts":{"a":"b"}}')
check(answered('Added the stored parts for "Covet"'), 'one inside it is stored')

capture('model=covet|parts=big|vars=1', ',"cfg":{"bytes":32001,"parts":{"a":"b"}}')
check(answer().added == true and #list() == 2 and list()[2].spawn == nil,
  'a new car over the limit is listed without its parts')
check(inConsole('came with a 32001 byte configuration, over the 32000 byte limit') ~= nil,
  'and the console says why')

-- ---------------------------------------------------------------------------
-- 3. Saved sets
-- ---------------------------------------------------------------------------
save('Two Cars')
check(answered('Saved "Two Cars" (2 car(s), Parts)'), 'a set is saved')

local open = io.open
io.open = function (path, mode)
  if mode == 'w' and path:find('Blocked', 1, true) then return nil, 'denied' end
  return open(path, mode)
end
save('Blocked')
io.open = open
check(answer().added == false and answered('Could not write that garage set'),
  'a set that cannot be written is said to the admin')
check(inConsole('Could not write garage set "Blocked": denied') ~= nil, 'and why, in the console')

S.write('Garage/Broken.json', '{ not json')
set('Broken')
check(answered('the file for "Broken" could not be read') and #S.data('garage.json').list == 2,
  'a broken set is refused and the list is as it was')
-- An entry from before the signature was split, one with none, and no mode.
S.write('Garage/Old.json', '{"list":[{"model":"pickup","sig":"model=pickup|parts=p|vars=1"},{"model":"bus"}]}')
set('Old', true)
check(answered('Added "Old": 1 car(s), 3 on the list'), 'an old set adds its one whole entry')
check(S.data('garage.json').list[3].partsSig == 'model=pickup|parts=p', 'with its parts half worked out')

for i = 1, 27 do S.write('Garage/Set ' .. i .. '.json', '{"list":[]}') end
save('One Too Many')
check(answer().added == false and answered('Too many saved garage sets (30)'), 'the 31st set is refused')
save('Two Cars')
check(answer().added == true and #sets() == 30, 'but a set already there can be saved over')

-- ---------------------------------------------------------------------------
-- 4. A full list
-- ---------------------------------------------------------------------------
for i = 4, 60 do capture('model=covet|parts=n' .. i .. '|vars=1') end
check(#list() == 60, 'the list holds 60 (got ' .. #list() .. ')')
capture('model=covet|parts=n61|vars=1')
check(answer().added == false and answered('Garage List is full (60 entries)'), 'and no 61st')
S.write('Garage/Other.json', '{"mode":"parts","list":[{"model":"bus","sig":"model=bus|parts=b|vars=1"}]}')
set('Other', true)
check(answer().added == false and answered('would need 61 entries'), 'nor one from a set')

-- ---------------------------------------------------------------------------
-- 5. Not while a session is under way
-- ---------------------------------------------------------------------------
RM_onSaveLayout(0, '{"name":"G","width":20,"checkpoints":[{"x":0,"y":0,"z":0,"hx":0,"hy":1},'
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},{"x":100,"y":100,"z":0,"hx":0,"hy":-1}]}')
RM_onLoadLayout(0, '{"name":"G"}')
RM_onSetSpectating(0, '{"spectating":true}')
RM_onGenerateGrid(0)
RM_onStartCountdown(0)
for _ = 1, 70 do RM_CountdownTick() end
check(S.last('RM_Update').phase == 'racing', 'a race is running')
set('Two Cars')
check(answered('Finish the session before loading a different garage set'), 'no set is loaded')
set('Two Cars', true)
check(answered('Finish the session before adding another garage set'), 'nor added')
RM_onEndRace(0)

-- ---------------------------------------------------------------------------
-- 6. What a restart, or a reload of the plugin files, reads back
-- ---------------------------------------------------------------------------
S.write('garage.json', '{"enforce":true,"mode":"strict","list":[{"model":"bus","sig":"model=bus|parts=b|vars=1"}]}')
S.boot()
S.sent = {}
RM_onRequestState(1)
local g = S.last('RM_Garage', 1)
check(#g.garage == 1 and g.garage[1].model == 'bus' and g.garageMode == 'strict'
  and g.garageEnforce == true, 'the file as it is now, not the list from before')
S.write('garage.json', '{ not json')
S.boot()
S.sent = {}
RM_onRequestState(1)
g = S.last('RM_Garage', 1)
check(inConsole('starting with an empty garage') ~= nil and #g.garage == 0
  and g.garageMode == 'parts' and g.garageEnforce == false, 'a broken file: an empty list, not enforcing')

done()
