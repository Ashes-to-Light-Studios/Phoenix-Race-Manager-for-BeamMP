-- Headless test for THE SETTINGS TABLE (server/RaceManager/settings.lua) and
-- config.json, against the real server plugin.
--
--   * Loading the file alone defines nothing.
--   * Every setting is listed once, and ships inside its own limits.
--   * A new server writes every config.json setting, at what it ships as.
--   * Both ends of a setting's range load, reach the race and are written back;
--     past either end, or the wrong type, it keeps what it ships as.
--   * A fraction in a whole-number setting is cut to the whole number.
--   * What only the panel sets is not read from config.json, nor written to it.
--   * A hot reload of main.lua reads the table again.
--
-- Run from the repo root: lua5.3 tests/settings_test.lua

local check, done = dofile('tests/lib/check.lua')('settings_test')
local S = dofile('tests/lib/server.lua')({ [0] = 'Admin' })

-- ---------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------
local before = {}
for k in pairs(_G) do before[k] = true end
local settings = dofile('server/RaceManager/settings.lua')
for k in pairs(_G) do check(before[k], 'settings.lua alone defines no globals (got ' .. tostring(k) .. ')') end

local function limit(b) return settings.FIXED[b] or b end
do
  local seen = {}
  for _, list in ipairs({ settings.SERVER, settings.RULES }) do
    for _, s in ipairs(list) do
      local key, kind = s[1], s[2]
      check(not seen[key], key .. ' is listed once')
      check(settings.FIXED[key] == nil, key .. ' is not a ceiling as well')
      seen[key] = true
      if kind == 'bool' then
        check(type(s.default) == 'boolean', key .. ' ships on or off')
      elseif type(kind) == 'table' then
        check(kind[s.default], key .. ' ships as one of its own words')
      elseif kind ~= 'own' then
        check(kind == 'int' or kind == 'half' or kind == 'num', key .. ' has a kind')
        local lo, hi = limit(s[3]), limit(s[4])
        check(type(lo) == 'number' and type(hi) == 'number' and lo < hi, key .. ' has limits')
        check(s.default >= lo and s.default <= hi, key .. ' ships inside them')
      end
    end
  end
end

-- ---------------------------------------------------------------------------
-- A server started on this config.json
-- ---------------------------------------------------------------------------
local out = {}
local say = print
print = function (...) out[#out + 1] = table.concat({ ... }, ' ') end

local function start(config)
  out = {}
  os.remove(S.DATA .. '/rules.json')
  if config then S.write('config.json', config) end
  S.boot()
  return S.data('config.json')
end
local function inForce(key) return require('rules').read(key) end
local function isRule(key)
  for _, s in ipairs(settings.RULES) do if s[1] == key then return true end end
  return false
end
local function logged(text)
  for _, line in ipairs(out) do if line:find(text, 1, true) then return true end end
  return false
end
-- { key = value } as config.json, whatever the type.
local function json(t)
  local parts = {}
  for k, v in pairs(t) do
    parts[#parts + 1] = '"' .. k .. '": ' .. (type(v) == 'string' and '"' .. v .. '"' or tostring(v))
  end
  return '{' .. table.concat(parts, ',') .. '}'
end
-- Every config.json setting `pick` gives a value for, on one start, and then
-- `want` (default: the same value) on disk and in the race.
local function tryAll(label, pick, want)
  local config = {}
  for _, s in ipairs(settings.CONFIG) do
    if s[2] ~= 'own' then config[s[1]] = pick(s) end
  end
  local disk = start(json(config))
  for _, s in ipairs(settings.CONFIG) do
    local key = s[1]
    if config[key] ~= nil then
      local expect = config[key]
      if want then expect = want(s, expect) end
      check(disk[key] == expect, key .. ' ' .. label .. ': config.json says ' .. tostring(disk[key])
        .. ', not ' .. tostring(expect))
      if isRule(key) then
        check(inForce(key) == expect, key .. ' ' .. label .. ': the race runs on '
          .. tostring(inForce(key)) .. ', not ' .. tostring(expect))
      end
    end
  end
end
local function ships(s) return s.default end
local function numeric(s) return s[2] == 'int' or s[2] == 'half' or s[2] == 'num' end

-- ---------------------------------------------------------------------------
-- 2. A new server
-- ---------------------------------------------------------------------------
do
  local disk = start()
  for _, s in ipairs(settings.CONFIG) do
    if type(s.default) == 'table' then
      check(type(disk[s[1]]) == 'table' and #disk[s[1]] == 0, s[1] .. ' is written, and empty')
    else
      check(disk[s[1]] == s.default, s[1] .. ' is written as it ships')
    end
  end
  for _, s in ipairs(settings.RULES) do
    check(inForce(s[1]) == s.default, s[1] .. ' is in force as it ships')
    if s.panel then check(disk[s[1]] == nil, s[1] .. ' is not a config.json setting') end
  end
  for key in pairs(settings.FIXED) do check(disk[key] == nil, key .. ' is not written') end

  -- By hand, not from the table: what a server must never ship as.
  check(disk.onlineFeatures == false, 'a new server does not go online by itself')
  check(disk.moderatorPassword == '', 'and has no moderator password')
  check(disk.enableCheckpointSkipPenalty == false and disk.resetPenalty == false
    and disk.tireWear == false and disk.pitStopsRequired == 0, 'and no scoring rule is on')
  check(disk.totalLaps == 5 and disk.maxResets == -1 and inForce('raceMode') == 'laps',
    'and a race is 5 laps with unlimited resets')
end

-- ---------------------------------------------------------------------------
-- 3. Each end of a range, and past it
-- ---------------------------------------------------------------------------
-- Settings main.lua moves away from one another (blueFlagClear above
-- blueFlagWithin, and so on) are right at only one end: see 5.
local TIED = { ghostMinSeconds = true, ghostMaxSeconds = true, paceArmAt = true, paceGreenAt = true,
  paceGreenNear = true, paceGreenFar = true, paceReadyAt = true, blueFlagWithin = true, blueFlagClear = true }

tryAll('at its lowest', function (s) if numeric(s) and not TIED[s[1]] then return limit(s[3]) end end)
tryAll('at its highest', function (s) if numeric(s) and not TIED[s[1]] then return limit(s[4]) end end)
tryAll('under its lowest', function (s) if numeric(s) then return limit(s[3]) - 1 end end, ships)
check(logged('totalLaps = 0 is outside 1..500, keeping 5'), 'and the log says what was refused')
tryAll('over its highest', function (s) if numeric(s) then return limit(s[4]) + 1 end end, ships)
tryAll('as a word', function (s) if numeric(s) then return 'lots' end end, ships)
tryAll('with a fraction', function (s)
  if s[2] == 'int' then return limit(s[3]) + 0.7 end
end, function (_, v) return math.floor(v) end)
tryAll('between half seconds', function (s)
  if s[2] == 'half' then return limit(s[3]) + 0.8 end
end, function (_, v) return math.floor(v * 2 + 0.5) / 2 end)

-- ---------------------------------------------------------------------------
-- 4. Switches and words
-- ---------------------------------------------------------------------------
tryAll('turned over', function (s) if s[2] == 'bool' then return not s.default end end)
tryAll('as a number', function (s) if s[2] == 'bool' or type(s[2]) == 'table' then return 1 end end, ships)
tryAll('as a word it does not take', function (s)
  if type(s[2]) == 'table' then return 'nope' end
end, ships)
for n = 1, 4 do
  tryAll('as its word ' .. n, function (s)
    if type(s[2]) ~= 'table' then return nil end
    local words = {}
    for w in pairs(s[2]) do words[#words + 1] = w end
    table.sort(words)
    return words[n]
  end)
end

-- ---------------------------------------------------------------------------
-- 5. What main.lua checks itself
-- ---------------------------------------------------------------------------
do
  local disk = start('{"ghostMinSeconds":20,"ghostMaxSeconds":4,"paceGreenAt":60,"paceArmAt":30,'
    .. '"paceGreenNear":30,"paceGreenFar":9,"paceReadyAt":2,"blueFlagWithin":9,"blueFlagClear":3}')
  check(disk.ghostMinSeconds == 4 and disk.ghostMaxSeconds == 20, 'ghost seconds the wrong way round are swapped')
  check(disk.paceArmAt == 120, 'the pace lap arms clear of the green')
  check(disk.paceGreenNear == 9 and disk.paceGreenFar == 30 and disk.paceReadyAt == 30,
    'the green zone is swapped, with GET READY before it')
  check(disk.blueFlagClear == 18, 'the blue flag clears later than it shows')

  disk = start('{"adminPassword":"","moderatorPassword":"mod","admins":["Zed"],"updateRepo":"../x"}')
  check(disk.adminPassword == 'phoenix', 'an empty admin password is not taken')
  check(disk.moderatorPassword == 'mod' and disk.admins[1] == 'Zed', 'a moderator password and an admin are')
  check(disk.updateRepo == 'Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP', 'a bad updateRepo is not')

  disk = start('{"raceMode":"timed","gridMode":"random","maxTotalLaps":9,"oldThing":3}')
  check(inForce('raceMode') == 'laps' and inForce('gridMode') == 'quali', 'a panel rule is not read from config.json')
  check(disk.raceMode == nil and disk.gridMode == nil and disk.oldThing == nil, 'nor kept there')
  check(logged('gridMode, oldThing, raceMode are not settings'), 'and the log names them')
end

-- ---------------------------------------------------------------------------
-- 6. A hot reload: BeamMP runs main.lua again and keeps what it required
-- ---------------------------------------------------------------------------
do
  package.loaded.settings = { defaults = function () error('the old settings.lua was used') end }
  check(pcall(S.boot), 'main.lua reads settings.lua again')
  check(package.loaded.settings.RULES ~= nil, 'and leaves the new one for the others')
end

print = say
done()
