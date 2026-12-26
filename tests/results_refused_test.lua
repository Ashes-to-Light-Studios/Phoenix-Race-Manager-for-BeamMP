-- Headless test for RESULTS THAT CANNOT GO WHERE THEY ARE SENT: a copy too large
-- for one event, a correction the disk refuses, a clear that fails. And the
-- folder the Admin panel names on a host that is not Windows.
-- Where they go when nothing is in the way is in results_save_test.
--
-- Run:  lua tests/results_refused_test.lua

local check, done = dofile('tests/lib/check.lua')('results_refused_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin', [1] = 'Alice', [2] = 'Bob' })

local said = {}
print = function (...) said[#said + 1] = table.concat({ ... }, ' ') end
local function inConsole(text)
  for i = #said, 1, -1 do
    if said[i]:find(text, 1, true) then return said[i] end
  end
end
local function chatTo(pid, text)
  for _, c in ipairs(S.chat) do
    if c.to == pid and c.msg:find(text, 1, true) then return c.msg end
  end
end
local function lap(pid) RM_onLap(pid, '{"lapTime":60}') end
local function race()
  RM_onGenerateGrid(0)
  RM_onStartCountdown(0)
  for _ = 1, 70 do RM_CountdownTick() end
  S.sent, S.chat = {}, {}
  lap(1); lap(2); lap(1); lap(2)
  for _ = 1, 60 do RM_Tick() end      -- it closes 5 s after the last car is home
end

-- ---------------------------------------------------------------------------
-- 1. The results folder, off Windows: PWD, when BeamMP's own config is in it
-- ---------------------------------------------------------------------------
local realOpen, realConfig, realEnv = io.open, package.config, os.getenv
local folder = { at = '/srv/beammp', isBeamMP = true }
io.open = function (path, mode)
  if path == folder.at .. '/ServerConfig.toml' then
    if not folder.isBeamMP then return nil end
    return { close = function () end }
  end
  return realOpen(path, mode)
end
os.getenv = function (name) return name == 'PWD' and folder.at or realEnv(name) end
local function folderNamed()
  S.boot()
  S.sent = {}
  package.config = '/' .. realConfig:sub(2)
  RM_onLogin(0, '{"password":"phoenix"}')
  RM_onRequestState(0)
  package.config = realConfig
  return (S.last('RM_Update', 0) or {}).resultsPath
end
check(folderNamed() == '/srv/beammp/Resources/Server/PhoenixRM Server/Data/results',
  'the panel names the whole path')
folder.isBeamMP = false
check(folderNamed() == nil, 'PWD without a ServerConfig.toml is somewhere else: no path rather than a guess')
check(inConsole('Results folder: Resources/Server/PhoenixRM Server/Data/results') ~= nil,
  'and the console names it from the server folder')
io.open, os.getenv = realOpen, realEnv

-- ---------------------------------------------------------------------------
-- 2. Too large to send, with nothing to leave out
-- ---------------------------------------------------------------------------
RM_onSetReadyCheck(0, '{"on":false}')
for pid = 0, 2 do RM_onPlayerJoin(pid) end
RM_onSaveLayout(0, '{"name":"G","width":20,"checkpoints":[{"x":0,"y":0,"z":0,"hx":0,"hy":1},'
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},{"x":100,"y":100,"z":0,"hx":0,"hy":-1}]}')
RM_onLoadLayout(0, '{"name":"G"}')
RM_onSetSpectating(0, '{"spectating":true}')
RM_onSetTotalLaps(0, '{"laps":2}')
RM_onSetPaceLap(0, '{"enabled":false}')
RM_onSetResultsSave(0, '{"admins":true,"laps":false}')

local cup = require('cup')
local cupLines = cup.resultsLines
cup.resultsLines = function () return { string.rep('x', 60000) } end
race()
check(S.last('RM_Update').phase == 'finished', 'the race is over')
check(S.last('RM_ResultsFile') == nil, 'too large for one event: no copy is sent')
check((chatTo(0, 'too large to send to your PC') or ''):match('bytes%)%.$') ~= nil,
  'the admin is told, and of no server copy, because there is none')
RM_onSetResultsSave(0, '{"server":true}')
race()
check(chatTo(0, 'the server copy is complete') ~= nil, 'with one, they are told it is complete')
cup.resultsLines = cupLines

-- ---------------------------------------------------------------------------
-- 3. A correction the disk refuses
-- ---------------------------------------------------------------------------
race()
io.open = function (path, mode)
  if mode == 'w' and path:find('/results/', 1, true) then return nil, 'denied' end
  return realOpen(path, mode)
end
S.sent = {}
RM_onSteward(0, '{"pid":2,"action":"dq","reason":"Contact"}')
for _ = 1, 40 do RM_Tick() end
io.open = realOpen
check(inConsole('Failed to write results: denied') ~= nil, 'the console says the file was not rewritten')
local copy = S.last('RM_ResultsFile', 0)
check(copy ~= nil and copy.text:find('Disqualified - Contact', 1, true) ~= nil,
  'and the admin\'s copy still has the ruling')

-- ---------------------------------------------------------------------------
-- 4. Clear Results Cache
-- ---------------------------------------------------------------------------
local realRemove = os.remove
os.remove = function () error('denied') end
S.chat = {}
RM_onClearResults(0)
os.remove = realRemove
check(inConsole('Failed to clear results cache') ~= nil and chatTo(-1, 'Results cache cleared') == nil,
  'a clear that fails is not announced as done')
RM_onClearResults(0)
check((chatTo(-1, 'Results cache cleared by Admin') or ''):find('(2 files removed from Resources/', 1, true) ~= nil,
  'and one that works says how many went')

done()
