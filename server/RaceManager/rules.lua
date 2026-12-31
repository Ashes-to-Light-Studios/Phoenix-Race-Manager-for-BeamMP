-- PhoenixRM: RACE RULES THAT SURVIVE A RESTART (Data/rules.json), and saved rulesets
-- (docs/ARCHITECTURE.md).
--
-- A CHANGE IS FOUND, NOT REPORTED: every setter ends in broadcastState, which calls
-- M.sync, so a setter added later needs no call of its own. Comparisons only: it
-- runs on the 3 Hz pushes.
--
-- CONFIG.JSON STILL WINS WHERE IT WAS EDITED: a rule whose config.json value has
-- changed since the file was written (`base`) boots from config.json.
--
-- TRACK RULES FOLLOW THE TRACK: the joker lap and the pace lap apply only where the
-- loaded track allows them. Custom grid order is never kept: its pins belong to
-- drivers connected now.
--
-- NOTHING GLOBAL AT FILE SCOPE: RM_onRules comes from init().

local M = {}
local host, race, CFG

M.MAX_SETS = 30
M.MAX_NAME = 32
M.broken = nil       -- why Data/rules.json could not be read, or nil

local loaded = false  -- the file has been read: until then nothing is written
local sets = {}       -- { { name, rules } }, sorted by name
local written = {}    -- the live rules as last written
local active, atDefaults = nil, false  -- the set (or defaults) the live rules equal
local wireCache = nil
local dirty = false

-- Every rule a ruleset holds, and what a value may be: settings.lua's RULES.
local SPEC

-- The rules about contacts: set from the panel by key, and in config.json.
function M.aboutContacts(key) return key:match('^hit') ~= nil or key:match('^incident') ~= nil end
-- And review.lua's two, the same way.
function M.aboutReview(key) return key == 'reviewMinutes' or key == 'driverReports' end

local function rulesFile() return host.DATA_DIR .. '/rules.json' end

local function bound(b) return type(b) == 'string' and CFG[b] or b end

-- One value as the rule may hold it, or nil.
local function clean(s, v)
  local kind = s[2]
  if kind == 'bool' then
    if type(v) == 'boolean' then return v end
    return nil
  end
  if type(kind) == 'table' then
    return (type(v) == 'string' and kind[v]) and v or nil
  end
  v = tonumber(v)
  if not v or v ~= v then return nil end
  local lo, hi = bound(s[3]), bound(s[4])
  if kind == 'half' then return race.halfStep(v, lo, hi) end
  v = math.floor(v)
  if v < lo then v = lo elseif v > hi then v = hi end
  return v
end

-- A live rule as a ruleset holds it.
local function live(key)
  local v = race[key]
  if key == 'gridMode' and v == 'custom' then return 'quali' end
  return v
end

function M.snapshot()
  local t = {}
  for _, s in ipairs(SPEC) do t[s[1]] = live(s[1]) end
  return t
end

-- Every rule, each one checked, with the invariants the setters keep. A missing
-- or bad value takes `fill`'s.
local function complete(t, fill)
  t = type(t) == 'table' and t or {}
  local out = {}
  for _, s in ipairs(SPEC) do
    local v = clean(s, t[s[1]])
    if v == nil then v = fill[s[1]] end
    out[s[1]] = v
  end
  -- A lap race carries no clock, and a clock mode with none is a lap race.
  if out.raceMode == 'laps' then
    out.raceTimeLimit = 0
  elseif out.raceTimeLimit <= 0 then
    out.raceMode = 'laps'
  end
  if out.gridMode == 'heats' and out.heatCount == 0 then out.gridMode = 'quali' end
  return out
end

-- What config.json starts a server on.
local function defaults()
  local t = {}
  for _, s in ipairs(SPEC) do
    local v = CFG[s[1]]
    if v == nil then v = s.default end
    t[s[1]] = v
  end
  return complete(t, t)
end
M.defaults = defaults

local function same(a, b)
  for _, s in ipairs(SPEC) do
    if a[s[1]] ~= b[s[1]] then return false end
  end
  return true
end

local function rebuildWire()
  local names = {}
  for i, s in ipairs(sets) do names[i] = s.name end
  wireCache = { sets = names, active = active, atDefaults = atDefaults }
  dirty = true
end

-- Which saved set the live rules equal, if any. Run on a change only.
local function refreshMatch()
  local now = M.snapshot()
  local name = nil
  for _, s in ipairs(sets) do
    if same(s.rules, now) then name = s.name break end
  end
  local def = same(defaults(), now)
  if name ~= active or def ~= atDefaults or not wireCache then
    active, atDefaults = name, def
    rebuildWire()
  end
end

local function save()
  if M.broken then return false end
  if host.ensureDir then host.ensureDir() end
  local list = {}
  for i, s in ipairs(sets) do list[i] = { name = s.name, rules = s.rules } end
  local ok, err = host.writeFile(rulesFile(), host.jsonStringify({
    version = 1, base = defaults(), live = written, sets = list,
  }))
  if not ok then
    print('[PhoenixRM] Rules: could not write ' .. rulesFile() .. ': ' .. tostring(err))
    return false
  end
  return true
end

-- Put a complete rules table in force. Returns what the loaded track refused.
local function apply(want)
  local t, notes = {}, {}
  for k, v in pairs(want) do t[k] = v end
  if t.jokerEnabled and (race.jokerGates or 0) == 0 then
    t.jokerEnabled = false
    notes[#notes + 1] = 'Joker lap left off: this track has no Joker Route.'
  end
  if t.paceLap and race.pointToPoint then
    t.paceLap = false
    notes[#notes + 1] = 'Pace lap left off: this track is a sprint stage.'
  end
  -- A different heat count is a different program: the old draw is dropped.
  if t.heatCount ~= race.heatCount and host.dropHeatDraw then host.dropHeatDraw() end
  for k, v in pairs(t) do race[k] = v end
  return notes
end

-- ---------------------------------------------------------------------------
-- What main.lua asks
-- ---------------------------------------------------------------------------
-- The live rules written, if one has moved.
local function keep()
  for i = 1, #SPEC do
    local k = SPEC[i][1]
    if live(k) ~= written[k] then
      written = M.snapshot()
      save()
      refreshMatch()
      return
    end
  end
end

-- THE LOBBY'S RACE SETUP PAGE. pid -> true while an admin has it open: they get every
-- rule once, then each one that moves, whoever moved it. `sent` is what they all have.
local watching, sent, sentSets = {}, {}, nil

local function tell(pid, t) MP.TriggerClientEvent(pid, 'RM_RuleSheet', Util.JsonEncode(t)) end

local function sheetSync()
  if next(watching) == nil then return end
  local moved
  for i = 1, #SPEC do
    local k = SPEC[i][1]
    -- race[k], not live(): a grid set by hand is worth showing.
    if race[k] ~= sent[k] then
      moved = moved or {}
      moved[k], sent[k] = race[k], race[k]
    end
  end
  local names = wireCache ~= sentSets and wireCache or nil
  if not moved and not names then return end
  sentSets = wireCache
  for pid in pairs(watching) do
    -- Logged out or gone: no more of it.
    if host.isAdmin(pid) then tell(pid, { v = moved, sets = names }) else watching[pid] = nil end
  end
end

-- From broadcastState.
function M.sync()
  if not loaded then return end
  keep()
  sheetSync()
end

-- For RM_Update: admins' targeted sends, and the first broadcast after a
-- change. nil otherwise.
function M.wire(targetPid, isAdmin)
  if targetPid == nil then
    if not dirty then return nil end
    dirty = false
  elseif not isAdmin then
    return nil
  end
  return wireCache
end

-- ---------------------------------------------------------------------------
-- The panel's Rulesets row
-- ---------------------------------------------------------------------------
function M.cleanName(v)
  if type(v) ~= 'string' then return nil end
  v = v:gsub('%c', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
  if v == '' or #v > M.MAX_NAME then return nil end
  if utf8 and utf8.len and not utf8.len(v) then return nil end
  return v
end

local function notice(pid, msg)
  -- On the setup page they pressed it on, which covers the panel's notices.
  if watching[pid] then return tell(pid, { msg = msg }) end
  MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({ kind = 'session', msg = 'Rulesets', sub = msg }))
end

local function findSet(name)
  local low = name:lower()
  for i, s in ipairs(sets) do
    if s.name:lower() == low then return i, s end
  end
end

local function who(pid) return tostring(MP.GetPlayerName(pid) or pid) end

-- Idle-locked, as each rule's own switch is.
local function load(pid, want, label)
  if host.underWay() then
    return notice(pid, 'Finish the session before loading other rules.')
  end
  local notes = apply(want)
  host.broadcast()
  local msg = '[PhoenixRM] ' .. label .. ' loaded by ' .. who(pid)
  MP.SendChatMessage(-1, msg)
  print(msg .. (#notes > 0 and (' (' .. table.concat(notes, ' ') .. ')') or ''))
  notice(pid, label .. ' loaded.' .. (#notes > 0 and (' ' .. table.concat(notes, ' ')) or ''))
end

-- ---------------------------------------------------------------------------
-- One rule at a time, as text: the server console (console.lua)
-- ---------------------------------------------------------------------------
-- The rules whose own switches the panel leaves open during a session.
local ANYTIME = {
  luckyDog = true, lapsBack = true, blueFlags = true, cautionLastLaps = true, gwcAttempts = true,
  cautionMode = true, cautionSpeed = true, cautionSpeedUnit = true, cautionSpeedWarn = true,
  cautionSpeedLimiter = true, cautionSpeedLeader = true, cautionCatchGap = true,
  cautionLeaderOnly = true, pitSpeed = true, pitSpeedUnit = true, pitSpeedLimiter = true,
  pitLaneRadius = true, ghostQuali = true, ghostQualiInvisible = true,
  reviewMinutes = true, driverReports = true,
}
local YES = { on = true, yes = true, ['true'] = true }
local NO  = { off = true, no = true, ['false'] = true }

local function find(key)
  for _, s in ipairs(SPEC) do if s[1] == key then return s end end
end

function M.read(key) return race[key] end

-- What a rule takes: 'on or off', 'laps, timed or endurance', '1 to 999'.
function M.takes(key)
  local s = find(key)
  if not s then return nil end
  if s[2] == 'bool' then return 'on or off' end
  if type(s[2]) == 'table' then
    local t = {}
    for k in pairs(s[2]) do t[#t + 1] = k end
    table.sort(t)
    local last = table.remove(t)
    return table.concat(t, ', ') .. ' or ' .. last
  end
  return string.format('%g to %g', bound(s[3]), bound(s[4]))
end

-- true and what the track refused with it, or false and why not. Out of range
-- is refused, not clamped: whoever typed it cannot see a slider stop.
function M.setOne(key, text)
  local s = find(key)
  if not s then return false, 'There is no such rule.' end
  local low, v = tostring(text):lower(), nil
  if s[2] == 'bool' then
    if YES[low] then v = true elseif NO[low] then v = false end
  elseif type(s[2]) == 'table' then
    for k in pairs(s[2]) do if k:lower() == low then v = k end end
  else
    local n = tonumber(low)
    if n and n >= bound(s[3]) and n <= bound(s[4]) then v = clean(s, n) end
  end
  if v == nil then return false, 'It takes ' .. M.takes(key) .. '.' end
  if host.underWay() and not ANYTIME[key] then
    return false, 'Not while a session is running: end it first.'
  end
  local want = M.snapshot()
  want[key] = v
  -- A time limit picks the race type that has one, and 0 goes back to laps.
  if key == 'raceTimeLimit' then
    want.raceMode = v == 0 and 'laps' or (want.raceMode == 'laps' and 'timed' or want.raceMode)
  end
  want = complete(want, want)
  if want[key] ~= v then
    return false, key == 'raceMode' and 'Set the race time first.' or 'Draw up the heats first.'
  end
  -- The pins are the connected drivers' own: a rule beside them leaves them be.
  if race.gridMode == 'custom' and key ~= 'gridMode' then want.gridMode = 'custom' end
  local notes = table.concat(apply(want), ' ')
  host.broadcast()
  if race[key] ~= v then return false, notes end
  return true, notes
end

local OPS = {}

-- Every rule as the setup page needs it, in the console's groups and words.
local function catalog()
  local ok, console = pcall(require, 'console')
  local out = {}
  for _, g in ipairs(ok and type(console) == 'table' and console.GROUPS or {}) do
    for _, e in ipairs(console.SETTINGS[g[1]]) do
      local s = find(e[2])
      -- Crash damage is PhoenixMP's own (race.crashSync).
      if s and (s[1] ~= 'crashDamage' or type(MP.SetCarDamage) == 'function') then
        local d = { key = s[1], group = g[1], name = e[1], what = e[3], unit = e[4],
          anytime = ANYTIME[s[1]] }
        if type(s[2]) == 'table' then
          d.of = {}
          for k in pairs(s[2]) do d.of[#d.of + 1] = k end
          table.sort(d.of)
        elseif s[2] ~= 'bool' then
          d.lo, d.hi, d.step = bound(s[3]), bound(s[4]), s[2] == 'half' and 0.5 or 1
        end
        out[#out + 1] = d
      end
    end
  end
  return out
end

function OPS.sheet(pid)
  sheetSync()   -- anyone already watching, before `sent` is set for all
  local v = {}
  for _, s in ipairs(SPEC) do v[s[1]], sent[s[1]] = race[s[1]], race[s[1]] end
  if not wireCache then rebuildWire() end
  watching[pid], sentSets = true, wireCache
  tell(pid, { defs = catalog(), v = v, sets = wireCache })
end

function OPS.close(pid) watching[pid] = nil end

-- { set = { { key, value }, ... } }, in order, up to the first the server refuses. A
-- pair because a race to the clock needs its time first.
function OPS.set(pid, _, d)
  local list = type(d.set) == 'table' and d.set or {}
  for i = 1, math.min(#list, 4) do
    local key, v = type(list[i]) == 'table' and list[i][1], type(list[i]) == 'table' and list[i][2]
    if type(key) ~= 'string' or v == nil or type(v) == 'table' or not find(key) then return end
    local was = race[key]
    local ok, note = M.setOne(key, v)
    if ok and race[key] ~= was then
      print('[PhoenixRM] ' .. key .. ' set to ' .. tostring(race[key]) .. ' by ' .. who(pid))
    end
    if not ok or note ~= '' then
      -- With the value it still has: the page is showing the one it asked for.
      tell(pid, { msg = note, v = { [key] = race[key] } })
    end
    if not ok then return end
  end
end

-- What touches no file, so a broken rules.json does not stop it.
local FREE = { defaults = true, sheet = true, close = true, set = true }

-- Either tier: overwriting a set is undone by saving it again.
function OPS.save(pid, name)
  if not name then return notice(pid, 'A ruleset name is 1 to ' .. M.MAX_NAME .. ' characters.') end
  local i = findSet(name)
  if not i and #sets >= M.MAX_SETS then
    return notice(pid, 'There are ' .. M.MAX_SETS .. ' saved rulesets already: delete one first.')
  end
  local entry = { name = name, rules = M.snapshot() }
  if i then sets[i] = entry else sets[#sets + 1] = entry end
  table.sort(sets, function (a, b) return a.name:lower() < b.name:lower() end)
  local kept = save()
  refreshMatch()
  rebuildWire()
  print('[PhoenixRM] Ruleset "' .. name .. '" ' .. (i and 'updated' or 'saved') .. ' by ' .. who(pid))
  notice(pid, (i and 'Updated "' or 'Saved "') .. name .. '".'
    .. (kept and '' or ' Data/rules.json could not be written, so it is gone after a restart.'))
  host.pushAdmins()
end

function OPS.load(pid, name)
  if not name then return end
  local _, s = findSet(name)
  if not s then return notice(pid, 'No ruleset is saved as "' .. name .. '".') end
  load(pid, s.rules, 'Ruleset "' .. s.name .. '"')
end

function OPS.defaults(pid)
  load(pid, defaults(), 'The server default rules')
end

-- ADMIN ONLY, like a garage set: nothing puts a deleted one back.
function OPS.delete(pid, name)
  if not host.requireFull(pid) then return end
  if not name then return end
  local i, s = findSet(name)
  if not i then return end
  table.remove(sets, i)
  save()
  refreshMatch()
  rebuildWire()
  print('[PhoenixRM] Ruleset "' .. s.name .. '" deleted by ' .. who(pid))
  notice(pid, 'Deleted "' .. s.name .. '".')
  host.pushAdmins()
end

function M.handle(pid, raw)
  if not host.requireAuth(pid) then return end
  local ok, d = pcall(Util.JsonDecode, raw or '')
  if not ok or type(d) ~= 'table' then return end
  local op = OPS[d.op]
  if not op then return end
  if M.broken and not FREE[d.op] then return notice(pid, M.broken) end
  op(pid, M.cleanName(d.name), d)
end

-- ---------------------------------------------------------------------------
-- Boot
-- ---------------------------------------------------------------------------
-- After applyConfigToRace: the file's rules over config.json's, except where
-- config.json was edited since.
function M.warm()
  loaded, M.broken = false, nil
  sets, written, active, atDefaults, wireCache = {}, {}, nil, false, nil
  local def = defaults()
  local data
  local f = io.open(rulesFile(), 'r')
  if f then
    local text = f:read('*a')
    f:close()
    local ok, t = pcall(host.jsonParse, text)
    if ok and type(t) == 'table' then
      data = t
    else
      M.broken = 'Data/rules.json does not parse, so race rules are not kept over a restart '
        .. 'and rulesets cannot be changed until it is fixed or removed on the server.'
      print('[PhoenixRM] Rules: ' .. M.broken)
    end
  end
  if data then
    local seen = {}
    for _, s in ipairs(type(data.sets) == 'table' and data.sets or {}) do
      if #sets >= M.MAX_SETS then break end
      local name = type(s) == 'table' and M.cleanName(s.name)
      if name and not seen[name:lower()] and type(s.rules) == 'table' then
        seen[name:lower()] = true
        -- A rule added since the set was saved runs at its default.
        sets[#sets + 1] = { name = name, rules = complete(s.rules, def) }
      end
    end
    table.sort(sets, function (a, b) return a.name:lower() < b.name:lower() end)
    if type(data.live) == 'table' then
      local want = complete(data.live, def)
      local base = type(data.base) == 'table' and data.base or {}
      local edited = {}
      for _, s in ipairs(SPEC) do
        local was = clean(s, base[s[1]])
        if was ~= nil and was ~= def[s[1]] then
          want[s[1]] = def[s[1]]
          edited[#edited + 1] = s[1]
        end
      end
      local notes = apply(complete(want, want))
      -- Only what needs reading: the count is in main.lua's summary line.
      if #edited > 0 or #notes > 0 then
        print(string.format('[PhoenixRM] Race rules restored from Data/rules.json%s%s',
          #edited > 0 and ('; from config.json, edited since: ' .. table.concat(edited, ', ')) or '',
          #notes > 0 and ('. ' .. table.concat(notes, ' ')) or ''))
      end
    end
  end
  written = M.snapshot()
  loaded = true
  -- Rewritten against this boot's config.json, or an edit after this one
  -- would be judged against an older base.
  if data then save() end
  refreshMatch()
end

-- For the event loop (loop.lua): a saved set's rules, a copy of them or nil; and a
-- table of rules put in force, which says what the track refused. It does its own
-- checking for a session under way.
function M.named(name)
  local _, s = findSet(name)
  if not s then return nil end
  local t = {}
  for k, v in pairs(s.rules) do t[k] = v end
  return t
end
function M.use(want) return apply(complete(want, defaults())) end

-- Saved rulesets, for the boot summary.
function M.count() return #sets end

-- The RM_onRules global, installed here and not at file scope: see the top.
function M.init(h)
  host, race, CFG = h, h.race, h.CFG
  SPEC = require('settings').RULES
  M.SPEC = SPEC
  loaded, dirty = false, false
  watching, sent, sentSets = {}, {}, nil
  sets, written, active, atDefaults, wireCache = {}, {}, nil, false, nil
  function RM_onRules(pid, raw) M.handle(pid, raw) end
end

return M
