-- PhoenixRM: config.json, THE SETTINGS FILE, beside layouts.json.
--
-- What each setting may be is settings.lua's. Read once at boot (written with
-- the built-ins on first run). A key the file omits keeps its built-in value and
-- an unknown key is ignored, so a trimmed file and an upgrade are both safe.
-- Every value is validated: one bad line costs that line, not the boot.
--
-- A plain table, and nothing global: BeamMP also runs this file on its own.

local M = {}

-- main.lua's, from init().
local auth, CFG, race
local ensureLayoutsDir, jsonParse, jsonStringify
local CONFIG_FILE

-- A config.json list as kept: trimmed strings, whole numbers as digits. Nil
-- for anything that is not a list, which keeps the one in force.
local function cleanList(v, key)
  if type(v) ~= 'table' then
    if v ~= nil then
      print('[PhoenixRM] config.json: ' .. key .. ' must be a list of BeamMP names or ids, ignored')
    end
    return nil
  end
  local out = {}
  for _, e in ipairs(v) do
    if type(e) == 'number' and e == math.floor(e) then e = string.format('%.0f', e) end
    if type(e) == 'string' then e = e:match('^%s*(.-)%s*$') end
    if type(e) == 'string' and e ~= '' then
      out[#out + 1] = e
    else
      print('[PhoenixRM] config.json: ' .. key .. ' has an entry that is not a name or id, skipped')
    end
  end
  return out
end

local function applyConfigTable(data)
  if type(data) ~= 'table' then return 0 end
  local applied = 0
  local function num(key, lo, hi)
    local v = tonumber(data[key])
    if v == nil then return end
    if v < lo or v > hi then
      print(string.format('[PhoenixRM] config.json: %s = %s is outside %s..%s, keeping %s',
        key, tostring(data[key]), tostring(lo), tostring(hi), tostring(CFG[key])))
      return
    end
    CFG[key] = v; applied = applied + 1
  end
  local function bool(key)
    if type(data[key]) ~= 'boolean' then return end
    CFG[key] = data[key]; applied = applied + 1
  end
  local function str(key, allowed)
    local v = data[key]
    if type(v) ~= 'string' or v == '' then return end
    if allowed and not allowed[v] then
      print('[PhoenixRM] config.json: ' .. key .. ' = "' .. v .. '" is not a valid value, ignored')
      return
    end
    CFG[key] = v; applied = applied + 1
  end

  str('adminPassword')
  -- Not str(): empty is how the moderator tier is turned OFF and must be obeyed.
  if type(data.moderatorPassword) == 'string' then
    CFG.moderatorPassword = data.moderatorPassword; applied = applied + 1
  end
  for _, key in ipairs({ 'admins', 'moderators' }) do
    local list = cleanList(data[key], key)
    if list then CFG[key] = list; applied = applied + 1 end
  end
  for _, s in ipairs(require('settings').CONFIG) do
    local key, kind = s[1], s[2]
    if kind == 'bool' then
      bool(key)
    elseif type(kind) == 'table' then
      str(key, kind)
    elseif kind ~= 'own' then
      local lo, hi = CFG[s[3]] or s[3], CFG[s[4]] or s[4]
      num(key, lo, hi)
      if kind == 'half' then
        CFG[key] = race.halfStep(CFG[key], lo, hi)
      elseif kind == 'int' then
        CFG[key] = math.floor(CFG[key])   -- as rules.lua's clean() has it
      end
    end
  end
  -- owner/name and nothing else: it becomes part of a URL a download job runs.
  if type(data.updateRepo) == 'string' then
    local repo = data.updateRepo
    -- The repo's old names. Every config.json saved before a move or rename
    -- names one, and only GitHub's redirect still reaches it. A fork's own
    -- repo is kept.
    local was = repo:lower()
    if was == 'aosjay13/beamng-race-manager-by-phoenix'
        or was == 'ashes-to-light-studios/phoenix-race-manager-for-beamng' then
      repo = 'Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP'
    end
    if #repo <= 140 and repo:match('^[%w][%w%-]*/[%w%-%._]+$') and not repo:find('..', 1, true) then
      CFG.updateRepo = repo; applied = applied + 1
    else
      print('[PhoenixRM] config.json: updateRepo is not owner/name, ignored')
    end
  end
  -- min above max would ghost nobody: swapped.
  if CFG.ghostMinSeconds > CFG.ghostMaxSeconds then
    print('[PhoenixRM] config.json: ghostMinSeconds is above ghostMaxSeconds; swapping them')
    CFG.ghostMinSeconds, CFG.ghostMaxSeconds = CFG.ghostMaxSeconds, CFG.ghostMinSeconds
  end
  -- The green threshold at or above the arming one fires at the release, so
  -- paceArmAt is pushed clear (not swapped: the numbers mean different things).
  if CFG.paceArmAt <= CFG.paceGreenAt then
    CFG.paceArmAt = CFG.paceGreenAt * 2
    print(string.format('[PhoenixRM] config.json: paceArmAt must be above '
      .. 'paceGreenAt or the green falls at the release; raised it to %.0fm',
      CFG.paceArmAt))
  end
  -- GET READY must come before the green can.
  if CFG.paceGreenFar < CFG.paceGreenNear then
    CFG.paceGreenNear, CFG.paceGreenFar = CFG.paceGreenFar, CFG.paceGreenNear
  end
  if CFG.paceReadyAt < CFG.paceGreenFar then
    CFG.paceReadyAt = CFG.paceGreenFar
    print(string.format('[PhoenixRM] config.json: paceReadyAt is inside the green '
      .. 'zone, so GET READY could come after the green; raised it to %.0fm', CFG.paceReadyAt))
  end
  -- blueFlagClear at or below blueFlagWithin has no hysteresis and strobes:
  -- pushed clear.
  if CFG.blueFlagClear <= CFG.blueFlagWithin then
    CFG.blueFlagClear = CFG.blueFlagWithin * 2
    print(string.format('[PhoenixRM] config.json: blueFlagClear must be above '
      .. 'blueFlagWithin or the flag strobes; raised it to %.1fs',
      CFG.blueFlagClear))
  end
  return applied
end

-- What config.json should say, defined once for the writer and the "already
-- this?" test in M.load (a mismatch would rewrite it every boot).
local function configFileText()
  -- Every one, empty or not, so each can be found in the file.
  local t = {}
  for _, s in ipairs(require('settings').CONFIG) do t[s[1]] = CFG[s[1]] end
  return jsonStringify(t)
end

function M.save(listsSet)
  ensureLayoutsDir()
  -- The lists are edited by hand while the server runs: a save keeps the edit,
  -- unless the caller has just changed them itself.
  if not listsSet then M.reloadLists() end
  local f = io.open(CONFIG_FILE, 'w')
  if not f then
    print('[PhoenixRM] Could not write ' .. CONFIG_FILE)
    return false
  end
  f:write(configFileText())
  f:close()
  return true
end

-- Push config.json's values into `race`, which was built before the file was
-- read.
function M.toRace()
  for _, s in ipairs(require('settings').RULES) do
    if not s.panel then race[s[1]] = CFG[s[1]] end
  end
  race.nametags       = CFG.nametags
  race.endDelay       = CFG.endDelay
  auth.adminPw        = CFG.adminPassword
  auth.modPw          = CFG.moderatorPassword
end

function M.load()
  local f = io.open(CONFIG_FILE, 'r')
  if not f then
    -- First run: write the shipped settings as a complete file to edit.
    if M.save() then
      print('[PhoenixRM] Wrote default settings to ' .. CONFIG_FILE)
    end
    return
  end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then
    -- A broken file never stops the boot.
    print('[PhoenixRM] ' .. CONFIG_FILE .. ' could not be read ('
      .. tostring(data) .. '); using built-in defaults')
    return
  end
  local n = applyConfigTable(data)
  -- Rewritten ONCE if not already what we would write: config.json is otherwise
  -- only written on first boot and a password change, so this is how an old file
  -- gains the readable layout and every setting added since. Values are the ones
  -- just loaded. Unknown keys are dropped, and named in the log.
  local unknown = {}
  for k in pairs(data) do
    if CFG[k] == nil then unknown[#unknown + 1] = tostring(k) end
  end
  if #unknown > 0 then
    table.sort(unknown)
    print('[PhoenixRM] config.json: ' .. table.concat(unknown, ', ')
      .. ' are not settings this plugin has; they do nothing and are not kept')
  end
  race.configCount = n
  if text ~= configFileText() then
    if M.save() then
      print('[PhoenixRM] Rewrote ' .. CONFIG_FILE
        .. ' with every setting, laid out to be edited')
    end
  end
end

-- The account lists again, from disk: an edit counts from the next join
-- without a restart. A file that will not read keeps the lists in force.
function M.reloadLists()
  local f = io.open(CONFIG_FILE, 'r')
  if not f then return end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then return end
  for _, key in ipairs({ 'admins', 'moderators' }) do
    local list = cleanList(data[key], key)
    if list then CFG[key] = list end
  end
end

-- The moderators list as on disk now.
function M.moderatorNames()
  M.reloadLists()
  return CFG.moderators
end

-- The admins list as on disk now.
function M.adminNames()
  M.reloadLists()
  return CFG.admins
end

function M.init(h)
  auth, CFG, race = h.auth, h.CFG, h.race
  ensureLayoutsDir, jsonParse, jsonStringify = h.ensureDir, h.jsonParse, h.jsonStringify
  CONFIG_FILE = h.DATA_DIR .. '/config.json'
end

return M
