-- PhoenixRM: THE CUP, series points across races.
--
-- A championship across races; only an admin ending it clears it. A CONSUMER of
-- results only: entered from finishSession (and the derby and drag ends),
-- reading the finished classification, so scoring can never affect who won. It
-- writes only its own tables and the roster (roster.lua), runs nothing per tick,
-- and lives on disk, so sessions, resets and restarts pass through it.
--
-- NOTHING GLOBAL AT FILE SCOPE: the RM_onCup* handlers come from init().

local M = {}

-- main.lua's, from init(). `roster` is roster.lua.
local race, players, authenticatedPlayers, roster, RM_PROTOCOL
local adminPayload, broadcastState, decodeNumber, decodeString
local ensureLayoutsDir, jsonParse, jsonStringify, makeDirectory
local raceClassification, requireAuth, requireFull, sessionAwards
local CUP_FILE
local CUPS_DIR   -- cups that were ended, one file each

local MAX_CUP_POSITIONS = 60     -- how deep a points table may go
local MAX_CUP_POINTS    = 9999   -- per position, and per bonus
local MAX_CUP_NAME      = 40
local MAX_CUP_ROUNDS    = 200
local MAX_SAVED_PRESETS = 30
local MAX_PRESET_NAME   = 28

-- Built-in scoring systems. Selecting one FILLS the table (a starting point). A
-- position past the end scores 0, so no trailing zeroes.
local CUP_PRESETS = {
  { key = '30p-aggressive', label = '30P Aggressive',
    race = { 30, 27, 25, 23, 20, 19, 18, 17, 16, 15, 14, 13,
             12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1 } },
  { key = '25p-aggressive', label = '25P Aggressive',
    race = { 25, 18, 15, 12, 10, 8, 6, 4, 2, 1 } },
  { key = '25p-moderate',   label = '25P Moderate',
    race = { 25, 20, 16, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1 } },
  { key = '24p-linear',     label = '24P Linear',
    race = { 24, 23, 22, 21, 20, 19, 18, 17, 16, 15, 14, 13,
             12, 11, 10,  9,  8,  7,  6,  5,  4,  3,  2,  1 } },
  { key = '35p-folk',       label = '35P Folk Race',
    race = { 35, 30, 25, 20, 18, 16, 15, 14, 13, 12, 11,
             10,  9,  8,  7,  6,  5,  4,  3,  2,  1 } },
  -- Podium only: score in the front three or not at all.
  { key = 'collision-course', label = 'Collision Course',
    race = { 3, 2, 1 } },
}

-- Bonuses as DATA: a pot, a discipline (`kind`, so fastest lap is never paid on
-- a derby), and who wins it. A new bonus is one row; the UI builds a control
-- per row.
local CUP_BONUSES = {
  { key = 'fastestLap',  kind = 'race',  label = 'Fastest Lap',
    award = function (ctx) return ctx.awards.fastestLapPid end },
  { key = 'halfwayLed',  kind = 'race',  label = 'Halfway Led',
    award = function (ctx) return ctx.awards.halfWayPid end },
  { key = 'hardCharger', kind = 'race',  label = 'Hard Charger',
    award = function (ctx) return ctx.awards.hardChargerPid end },
  -- Derby: only a real survivor ("last man standing"), not the top of a
  -- classification where everybody was demolished.
  { key = 'derbyWin',    kind = 'derby', label = 'Last Man Standing',
    award = function (ctx) return ctx.winnerPid end },
  -- Drag: the ladder, and the night's quickest single run.
  { key = 'dragWin',     kind = 'drag',  label = 'Event Win',
    award = function (ctx) return ctx.winnerPid end },
  { key = 'dragLowET',   kind = 'drag',  label = 'Low ET',
    award = function (ctx) return ctx.lowETPid end },
}

local function cupBonusesFor(kind)
  local out = {}
  for _, b in ipairs(CUP_BONUSES) do
    if b.kind == kind then out[#out + 1] = b end
  end
  return out
end

local function cupDefaultBonus()
  local t = {}
  for _, b in ipairs(CUP_BONUSES) do t[b.key] = 0 end
  return t
end

-- Built-ins only: this seeds the cup table, so `cup` does not exist yet. Saved
-- systems: cupAnyPresetByKey.
local function cupPresetByKey(key)
  for _, p in ipairs(CUP_PRESETS) do
    if p.key == key then return p end
  end
  return nil
end

local function cupCopyTable(src)
  local out = {}
  for i, v in ipairs(src or {}) do out[i] = v end
  return out
end

local function emptyCup() return {
  enabled = false,
  name    = '',
  round   = 0,        -- rounds SCORED so far; the next race is round + 1
  scoring = {
    preset = '30p-aggressive',
    race   = cupCopyTable(cupPresetByKey('30p-aggressive').race),
    -- Derbies score on their own table (a derby is not a ten-lap race), with
    -- the same default so an all-derby cup scores at once.
    derbyPreset = '30p-aggressive',
    derby  = cupCopyTable(cupPresetByKey('30p-aggressive').race),
    -- ...and drag a third: a ladder is a meeting. Same default.
    dragPreset = '30p-aggressive',
    drag   = cupCopyTable(cupPresetByKey('30p-aggressive').race),
    -- Empty: qualifying pays nothing unless told to.
    quali  = {},
    bonus  = cupDefaultBonus(),
    -- League rule: the fastest lap pays only with a finish.
    fastestLapRequiresFinish = true,
    -- What a DNF is worth (a league decision):
    --   'none'       nothing (the default)
    --   'classified' its place in the final classification, below every finisher
    --   'held'       the place it was RUNNING in when it stopped, so a retirement
    --                from second and a finish in second both score second
    dnfScoring = 'none',
  },
  -- An ARRAY: the codec emits only string keys, so an integer-keyed map would
  -- save as {} and lose every point.
  entries = {},       -- { { entryId, name, rounds = {}, adjustments = {} } }
  -- Qualifying, held until the race of its round banks it.
  pendingQuali = {},  -- { { entryId, pos, pts } }
  -- Scoring systems an admin saved, shaped like a built-in ({ key, label, race }).
  -- End Cup leaves these alone: a points table outlives the season.
  savedPresets = {},
} end
local cup, cupLoaded = emptyCup(), false

-- ---------------------------------------------------------------------------
-- Persistence
-- ---------------------------------------------------------------------------
-- Beside layouts.json, not under results/, which Clear Results Cache empties.
local function cupSanitizeTable(raw, cap)
  local out = {}
  for i, v in ipairs(type(raw) == 'table' and raw or {}) do
    if i > (cap or MAX_CUP_POSITIONS) then break end
    local n = math.floor(tonumber(v) or 0)
    if n < 0 then n = 0 elseif n > MAX_CUP_POINTS then n = MAX_CUP_POINTS end
    out[i] = n
  end
  -- Trailing zeroes carry nothing (past the end scores 0).
  while #out > 0 and out[#out] == 0 do out[#out] = nil end
  return out
end

local function loadCupFromDisk()
  local f = io.open(CUP_FILE, 'r')
  if not f then return end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. CUP_FILE .. ', starting with no cup')
    return
  end
  cup.enabled = data.enabled == true
  cup.name    = type(data.name) == 'string' and data.name:sub(1, MAX_CUP_NAME) or ''
  cup.round   = math.max(math.floor(tonumber(data.round) or 0), 0)

  -- Saved systems, sanitised like a live table; a nameless or empty one is dropped.
  -- The label is cleaned to the save rule and the key REBUILT from it, never read:
  -- the panel splices the key into Lua, and older builds stored any characters.
  -- Cleaning can merge two names; the first keeps the key, because the picker's
  -- `track by p.key` throws on a duplicate.
  cup.savedPresets = {}
  if type(data.savedPresets) == 'table' then
    local seen = {}
    for _, p in ipairs(data.savedPresets) do
      if type(p) == 'table' then
        local label = type(p.label) == 'string' and p.label or ''
        label = label:gsub('[^%w %-%_%.]', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
        local key = 'saved:' .. label:lower()
        local tbl = cupSanitizeTable(p.race)
        if label ~= '' and #tbl > 0 and not seen[key] then
          seen[key] = true
          cup.savedPresets[#cup.savedPresets + 1] = { key = key, label = label, race = tbl }
        end
      end
    end
  end

  -- Only when the file carries a scoring block: a truncated file must not leave
  -- an empty points table (which reads as "nobody scored").
  if type(data.scoring) == 'table' then
    local s = data.scoring
    cup.scoring.preset = type(s.preset) == 'string' and s.preset or 'custom'
    cup.scoring.race   = cupSanitizeTable(s.race)
    cup.scoring.quali  = cupSanitizeTable(s.quali)
    -- An older cup has no derby table: fall back to the race table, not to zero.
    if s.derby ~= nil then
      cup.scoring.derby = cupSanitizeTable(s.derby)
      cup.scoring.derbyPreset = type(s.derbyPreset) == 'string' and s.derbyPreset or 'custom'
    else
      cup.scoring.derby = cupCopyTable(cup.scoring.race)
      cup.scoring.derbyPreset = cup.scoring.preset
    end
    -- Same for drag.
    if s.drag ~= nil then
      cup.scoring.drag = cupSanitizeTable(s.drag)
      cup.scoring.dragPreset = type(s.dragPreset) == 'string' and s.dragPreset or 'custom'
    else
      cup.scoring.drag = cupCopyTable(cup.scoring.race)
      cup.scoring.dragPreset = cup.scoring.preset
    end
    cup.scoring.bonus  = cupDefaultBonus()
    for _, b in ipairs(CUP_BONUSES) do
      local n = math.floor(tonumber(type(s.bonus) == 'table' and s.bonus[b.key] or 0) or 0)
      if n < 0 then n = 0 elseif n > MAX_CUP_POINTS then n = MAX_CUP_POINTS end
      cup.scoring.bonus[b.key] = n
    end
    cup.scoring.fastestLapRequiresFinish = s.fastestLapRequiresFinish ~= false
    local dnf = tostring(s.dnfScoring or 'none')
    cup.scoring.dnfScoring =
      (dnf == 'classified' or dnf == 'held') and dnf or 'none'
  end

  cup.entries = {}
  for _, e in ipairs(type(data.entries) == 'table' and data.entries or {}) do
    local id = tonumber(e and e.entryId)
    if id and type(e.name) == 'string' then
      local entry = {
        entryId = math.floor(id),
        name    = e.name,
        rounds  = {},
        adjustments = {},
      }
      for _, r in ipairs(type(e.rounds) == 'table' and e.rounds or {}) do
        if type(r) == 'table' then entry.rounds[#entry.rounds + 1] = r end
      end
      for _, a in ipairs(type(e.adjustments) == 'table' and e.adjustments or {}) do
        if type(a) == 'table' and tonumber(a.delta) then
          entry.adjustments[#entry.adjustments + 1] = a
        end
      end
      cup.entries[#cup.entries + 1] = entry
    end
  end

  cup.pendingQuali = {}
  for _, q in ipairs(type(data.pendingQuali) == 'table' and data.pendingQuali or {}) do
    if type(q) == 'table' and tonumber(q.entryId) then
      cup.pendingQuali[#cup.pendingQuali + 1] = {
        entryId = math.floor(tonumber(q.entryId)),
        pos     = math.floor(tonumber(q.pos) or 0),
        pts     = math.floor(tonumber(q.pts) or 0),
      }
    end
  end
end

function M.get()
  if not cupLoaded then
    cupLoaded = true
    loadCupFromDisk()
    if cup.enabled then
      print(string.format('[PhoenixRM] Cup "%s" resumed: round %d, %d driver(s)',
        cup.name ~= '' and cup.name or 'unnamed', cup.round, #cup.entries))
    end
  end
  return cup
end

-- The cup as its file holds it. A kept cup (keepCup) is the same, so putting
-- one back is a copy.
local function cupText()
  return jsonStringify({
    version      = 1,
    enabled      = M.get().enabled,
    name         = cup.name,
    round        = cup.round,
    scoring      = cup.scoring,
    entries      = cup.entries,
    pendingQuali = cup.pendingQuali,
    savedPresets = cup.savedPresets,
  })
end

-- Saving IS publishing: every change comes through here, so clients always hear.
local function saveCupToDisk()
  M.broadcast()
  ensureLayoutsDir()
  local f, ferr = io.open(CUP_FILE, 'w')
  if not f then
    print('[PhoenixRM] Could not write ' .. CUP_FILE .. ': ' .. tostring(ferr))
    return false
  end
  f:write(cupText())
  f:close()
  return true
end

-- Has this cup anything to lose: a round banked, or a driver with an entry.
local function cupHasPoints()
  return M.get().round > 0 or #cup.entries > 0
end

M.hasPoints = cupHasPoints

-- Before its points go, the cup is written to a dated file of its own in
-- cups/, never over another. The path, or nil and why.
local function keepCup()
  ensureLayoutsDir()
  makeDirectory(CUPS_DIR)
  local name = cup.name:gsub('[^%w%-_]+', '_'):gsub('^_+', ''):gsub('_+$', '')
  local base = CUPS_DIR .. '/' .. os.date('%Y-%m-%d_%H-%M-%S') .. (name ~= '' and '_' .. name or '')
  local path, n = base .. '.json', 1
  while true do
    local probe = io.open(path, 'r')
    if not probe then break end
    probe:close()
    n = n + 1
    path = base .. '_' .. n .. '.json'
  end
  local f, err = io.open(path, 'w')
  if not f then return nil, tostring(err) end
  local ok, werr = f:write(cupText())
  f:close()
  if not ok then return nil, tostring(werr) end
  return path
end

-- A cup's points are about to go: only for a full admin, and only once they are
-- kept. True to go on. Nothing to lose is nothing to ask for.
local function cupLetGo(pid)
  if not cupHasPoints() then return true end
  if not requireFull(pid) then return false end
  local path, err = keepCup()
  if not path then
    MP.SendChatMessage(pid, '[PhoenixRM] The cup was NOT ended: a copy of it could not be '
      .. 'written on the server (' .. err .. ').')
    print('[PhoenixRM] Cup not ended: could not write a copy to ' .. CUPS_DIR .. ': ' .. err)
    return false
  end
  MP.SendChatMessage(pid, '[PhoenixRM] The old standings are kept on the server: ' .. path)
  print('[PhoenixRM] Cup "' .. cup.name .. '" kept in ' .. path)
  return true
end

-- ---------------------------------------------------------------------------
-- Standings
-- ---------------------------------------------------------------------------
-- Totals are DERIVED, never stored: a stored total would disagree with the
-- breakdown the first time anything was corrected. Each discipline is totalled
-- on its own and the grand total derived from them. `upTo`: as of that round.
local function cupEntryTotals(e, upTo)
  local rounds = e.rounds
  if upTo then
    rounds = {}
    for _, r in ipairs(e.rounds) do
      if (tonumber(r.round) or 0) <= upTo then rounds[#rounds + 1] = r end
    end
  end
  local t = {
    race  = { rounds = 0, wins = 0, points = 0, quali = 0, bonus = 0, hits = 0, total = 0 },
    derby = { rounds = 0, wins = 0, points = 0, bonus = 0, total = 0 },
    drag  = { rounds = 0, wins = 0, points = 0, bonus = 0, total = 0 },
    adjust = 0, rounds = #rounds, total = 0,
  }
  for _, r in ipairs(rounds) do
    -- No recognised kind is a race (written before the others existed).
    local kind = (r.kind == 'derby' or r.kind == 'drag') and r.kind or 'race'
    local side = t[kind]
    side.rounds = side.rounds + 1
    side.points = side.points + (tonumber(r.racePts) or 0)
    -- A race is won by finishing first, a derby by being last running and a drag
    -- meeting by taking the ladder. Topping an ended-early classification wins
    -- nothing, or the wins column would disagree with the bonus.
    if kind == 'race' then
      if tonumber(r.racePos) == 1 then side.wins = side.wins + 1 end
    elseif r.status == 'winner' then
      side.wins = side.wins + 1
    end
    for _, b in ipairs(CUP_BONUSES) do
      side.bonus = side.bonus + (tonumber(r.bonus and r.bonus[b.key]) or 0)
    end
    if kind == 'race' then
      t.race.quali = t.race.quali + (tonumber(r.qualiPts) or 0)
      t.race.hits  = t.race.hits + (tonumber(r.hitPts) or 0)
    end
  end
  t.race.total  = t.race.points + t.race.quali + t.race.bonus + t.race.hits
  t.derby.total = t.derby.points + t.derby.bonus
  t.drag.total  = t.drag.points + t.drag.bonus
  for _, a in ipairs(e.adjustments) do
    t.adjust = t.adjust + (tonumber(a.delta) or 0)
  end
  -- Adjustments correct the CUP standing, outside every discipline.
  t.total = t.race.total + t.derby.total + t.drag.total + t.adjust
  return t
end

-- Cup standings, best first; ties on wins, then the earlier entry. Each row has
-- a combined position and one per discipline. As of round `upTo`, among the
-- entries `only` holds, when given.
local function cupStandings(upTo, only)
  local list = {}
  for _, e in ipairs(M.get().entries) do
    local t = (not only or only[e.entryId]) and cupEntryTotals(e, upTo)
    list[#list + 1] = t and {
      entryId  = e.entryId,
      name     = e.name,
      rounds   = t.rounds,
      -- Race side.
      raceRounds = t.race.rounds, raceWins = t.race.wins,
      racePts  = t.race.points, qualiPts = t.race.quali,
      raceBonusPts = t.race.bonus, raceHitPts = t.race.hits, raceTotal = t.race.total,
      -- Derby side.
      derbyRounds = t.derby.rounds, derbyWins = t.derby.wins,
      derbyPts = t.derby.points, derbyBonusPts = t.derby.bonus,
      derbyTotal = t.derby.total,
      -- Drag side.
      dragRounds = t.drag.rounds, dragWins = t.drag.wins,
      dragPts = t.drag.points, dragBonusPts = t.drag.bonus,
      dragTotal = t.drag.total,
      -- Combined.
      wins      = t.race.wins + t.derby.wins + t.drag.wins,
      bonusPts  = t.race.bonus + t.derby.bonus + t.drag.bonus,
      adjustPts = t.adjust,
      total     = t.total,
      -- The ledger, so the right adjustment can be removed.
      adjustments = e.adjustments,
    } or nil
  end
  local function rank(field, winField, posField)
    table.sort(list, function (a, b)
      if a[field] ~= b[field] then return a[field] > b[field] end
      if a[winField] ~= b[winField] then return a[winField] > b[winField] end
      return a.entryId < b.entryId
    end)
    for i, row in ipairs(list) do row[posField] = i end
  end
  rank('raceTotal',  'raceWins',  'racePos')
  rank('derbyTotal', 'derbyWins', 'derbyPos')
  rank('dragTotal',  'dragWins',  'dragPos')
  -- Combined last, so the array is left in the order the summary shows.
  rank('total', 'wins', 'pos')
  return list
end
function M.standings() return cupStandings() end

-- ---------------------------------------------------------------------------
-- Broadcast
-- ---------------------------------------------------------------------------
-- The cup has its own channel (RM_CupUpdate), pushed on change, never folded
-- into the 3 Hz state broadcast. Presets and bonuses ride along so the panel
-- renders what the server supports.

-- Built-ins, then saved systems. Every preset LOAD goes through this.
local function cupAnyPresetByKey(key)
  local builtin = cupPresetByKey(key)
  if builtin then return builtin end
  for _, p in ipairs(cup.savedPresets or {}) do
    if p.key == key then return p end
  end
  return nil
end

-- The picker's list: built-ins, then saved systems (flagged: only those Delete).
local function cupPresetList()
  local out = {}
  for _, p in ipairs(CUP_PRESETS) do
    out[#out + 1] = { key = p.key, label = p.label }
  end
  for _, p in ipairs(cup.savedPresets or {}) do
    out[#out + 1] = { key = p.key, label = p.label, saved = true }
  end
  return out
end

-- The bonus registry for the panel; `kind` groups each under its table.
local function cupBonusList()
  local out = {}
  for i, b in ipairs(CUP_BONUSES) do
    out[i] = {
      key   = b.key,
      kind  = b.kind,
      label = b.label,
      value = cup.scoring.bonus[b.key] or 0,
    }
  end
  return out
end

function M.broadcast(targetPid)
  if race.standIn then return end
  MP.TriggerClientEvent(targetPid or -1, 'RM_CupUpdate', Util.JsonEncode({
    rmProtocol   = RM_PROTOCOL,
    cupEnabled   = M.get().enabled,
    -- Does a cup EXIST, not is it scoring: a paused cup must not read as "No cup
    -- running" beside Start New Cup.
    cupExists    = (cup.name ~= '' or cup.round > 0 or #cup.entries > 0),
    cupName      = cup.name,
    round        = cup.round,
    preset       = cup.scoring.preset,
    racePoints   = cup.scoring.race,
    derbyPreset  = cup.scoring.derbyPreset,
    derbyPoints  = cup.scoring.derby,
    dragPreset   = cup.scoring.dragPreset,
    dragPoints   = cup.scoring.drag,
    qualiPoints  = cup.scoring.quali,
    bonuses      = cupBonusList(),
    presets      = cupPresetList(),
    fastestLapRequiresFinish = cup.scoring.fastestLapRequiresFinish,
    dnfScoring   = cup.scoring.dnfScoring,
    -- Qualifying entries waiting for the next race to bank them.
    pendingQuali = #cup.pendingQuali,
    standings    = cupStandings(),
    -- The roster and who is connected, for the admin to pair up.
    roster       = roster.list(),
    connected    = (function ()
      local out = {}
      for _, rec in pairs(players) do
        local entry = roster.entryFor(rec)
        -- Gone, so unbound: what they did still scores by name or account
        -- (roster.ensure).
        if rec.away and not entry then
          entry = roster.byName(rec.alias) or roster.byAccount(rec.account)
        end
        out[#out + 1] = {
          pid = rec.id, guest = rec.name, alias = rec.alias,
          entryId = entry and entry.id or nil,
          -- No BeamMP account: never recognized on join.
          isGuest = roster.accountFor(rec) == nil,
          -- Listed until the next grid, so their result can still be assigned.
          away = rec.away,
        }
      end
      table.sort(out, function (a, b) return a.pid < b.pid end)
      return out
    end)(),
  }))
end

-- A join or a leave: who is on the server rides the cup broadcast, which goes
-- out on a change to the cup. To the admins, whose lists name and assign them.
function M.listSend()
  for admin in pairs(authenticatedPlayers) do M.broadcast(admin) end
end

-- ---------------------------------------------------------------------------
-- Scoring
-- ---------------------------------------------------------------------------
local function cupFindEntry(entryId)
  for _, e in ipairs(M.get().entries) do
    if e.entryId == entryId then return e end
  end
  return nil
end

-- The cup entry for a driver, created on first sight. Keyed by roster entry, so
-- points survive a reconnect.
local function cupEntryFor(rec)
  local rosterEntry = roster.ensure(rec)
  if not rosterEntry then return nil end
  local e = cupFindEntry(rosterEntry.id)
  if e then
    -- The roster owns the name.
    e.name = rosterEntry.name
    return e
  end
  e = { entryId = rosterEntry.id, name = rosterEntry.name, rounds = {}, adjustments = {} }
  cup.entries[#cup.entries + 1] = e
  return e
end

-- This driver's championship total, or nil with no entry. READ-ONLY: cupEntryFor
-- would enrol everyone a heat draw looks at. nil, not 0: the draw sorts "not
-- raced" apart from "scored nothing".
function M.seasonPoints(rec)
  local rosterEntry = roster.entryFor(rec)
  if not rosterEntry then return nil end
  local e = cupFindEntry(rosterEntry.id)
  if not e then return nil end
  return cupEntryTotals(e).total
end

local function cupPointsFor(tableRef, pos)
  if not pos or pos < 1 then return 0 end
  return tonumber(tableRef[pos]) or 0
end

-- The qualifying ORDER, by best lap. Not qualiClassification(), which sorts by
-- grid slot: when qualifying ends that is where a driver STARTED it. No lap, no
-- position: left out.
local function cupQualiOrder()
  local list = {}
  for _, rec in pairs(players) do
    if rec.qualiBest then list[#list + 1] = rec end
  end
  table.sort(list, function (a, b)
    if a.qualiBest ~= b.qualiBest then return a.qualiBest < b.qualiBest end
    return a.id < b.id
  end)
  return list
end

-- Qualifying ended: work out its points and HOLD them for the race's round.
local function cupScoreQuali()
  if #cup.scoring.quali == 0 then return end   -- qualifying points are off
  cup.pendingQuali = {}
  for i, rec in ipairs(cupQualiOrder()) do
    local entry = cupEntryFor(rec)
    if entry then
      cup.pendingQuali[#cup.pendingQuali + 1] = {
        entryId = entry.entryId,
        pos     = i,
        pts     = cupPointsFor(cup.scoring.quali, i),
      }
    end
  end
  saveCupToDisk()
  print(string.format('[PhoenixRM] Cup: qualifying scored for %d driver(s), held for round %d',
    #cup.pendingQuali, cup.round + 1))
end

local function cupPendingFor(entryId)
  for _, q in ipairs(cup.pendingQuali) do
    if q.entryId == entryId then return q end
  end
  return nil
end

-- Pay out one discipline's bonuses (only its `kind`, so a derby never gets a
-- fastest lap); a zero bonus pays nothing. `byPid` maps a player id to the row
-- being written; a winner nobody scored is dropped.
local function cupAwardBonuses(kind, ctx, byPid)
  -- Said once, not again with every late ruling.
  local print = race.standIn and function () end or print
  for _, b in ipairs(cupBonusesFor(kind)) do
    local worth = tonumber(cup.scoring.bonus[b.key]) or 0
    if worth > 0 then
      local ok, winner = pcall(b.award, ctx)
      local target = ok and winner and byPid[winner] or nil
      if target then
        if b.key == 'fastestLap' and cup.scoring.fastestLapRequiresFinish
            and not target.classified then
          print('[PhoenixRM] Cup: fastest lap bonus withheld: ' .. target.entry.name
            .. ' did not finish')
        else
          target.row.bonus[b.key] = worth
          print(string.format('[PhoenixRM] Cup: %s +%d (%s)',
            target.entry.name, worth, b.label))
        end
      end
    end
  end
end

-- What each driver's row earned for its place, from the classification as it
-- stands: a finisher scores their place, a DSQ nothing (always), a DNF by
-- dnfScoring; then the bonuses. Also run again for a late ruling
-- (M.rescore), so qualifying's and the hits' points are not in here.
local function cupFillRace(final, byPid)
  for i, rec in ipairs(final) do
    local it = byPid[rec.id]
    if it then
      local classified = rec.finishTime ~= nil and rec.status ~= 'dsq'
      local dnf = rec.status == 'dnf'
      -- The position this driver is credited with, or nil for none at all.
      local scorePos = classified and i or nil
      if dnf then
        if cup.scoring.dnfScoring == 'classified' then
          scorePos = i
        elseif cup.scoring.dnfScoring == 'held' then
          -- The place they were RUNNING in; the classification if they stopped
          -- before a running order existed.
          scorePos = rec.heldPos or rec.dnfPos or i
        end
      end
      local r = it.row
      -- Only a real finish is a finishing position (and a win).
      r.racePos = classified and i or nil
      r.dnfPos  = dnf and scorePos or nil
      r.racePts = scorePos and cupPointsFor(cup.scoring.race, scorePos) or 0
      r.status  = classified and 'classified' or (rec.status == 'dsq' and 'dsq' or 'dnf')
      r.bonus   = {}
      it.classified = classified
    end
  end
  cupAwardBonuses('race', { awards = sessionAwards(final), final = final }, byPid)
end

-- A race ended. This is the only place a race round is banked. Returns the
-- round, and what a late ruling fills in again (M.rescore).
local function cupScoreRace()
  if cup.round >= MAX_CUP_ROUNDS then
    print('[PhoenixRM] Cup: round limit reached (' .. MAX_CUP_ROUNDS .. '), not scoring')
    return
  end
  local final  = raceClassification()
  local round  = cup.round + 1

  local scored, byPid = 0, {}
  for _, rec in ipairs(final) do
    local entry = cupEntryFor(rec)
    if entry then
      local pending = cupPendingFor(entry.entryId)
      local row = {
        kind     = 'race',
        round    = round,
        qualiPos = pending and pending.pos or nil,
        qualiPts = pending and pending.pts or 0,
        -- Hit points (hits.lua), when they count here: whole ones, a half up.
        hitPts   = race.hitCup == true and rec.hit and math.floor((rec.hit.p or 0) + 0.5) or nil,
      }
      entry.rounds[#entry.rounds + 1] = row
      byPid[rec.id] = { entry = entry, row = row }
      scored = scored + 1
    end
  end
  cupFillRace(final, byPid)

  cup.round = round
  cup.pendingQuali = {}
  saveCupToDisk()

  local standings = cupStandings()
  local leader = standings[1]
  print(string.format('[PhoenixRM] Cup "%s" round %d scored for %d driver(s)',
    cup.name ~= '' and cup.name or 'unnamed', round, scored))
  if leader then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Cup round %d scored: %s leads on %d point%s.',
      round, leader.name, leader.total, leader.total == 1 and '' or 's'))
  end
  -- The round this race banked, for the results file about to be written. With
  -- it, as they are now, the points tables and who is in the cup.
  local entries = {}
  for _, e in ipairs(cup.entries) do entries[e.entryId] = true end
  return round, { round = round, byPid = byPid, entries = entries,
    scoring = jsonParse(jsonStringify(cup.scoring)) }
end

-- The round `held` (cupScoreRace) banked, scored again from the classification
-- as race control has it now, on the points tables it was scored on. False when
-- none of its rows are in the cup any more: it was ended, or the round dropped.
-- Not saved here: M.save, once the live race is back.
function M.rescore(held)
  local where = {}
  for _, e in ipairs(M.get().entries) do
    for _, r in ipairs(e.rounds) do where[r] = e end
  end
  local any = false
  for pid, it in pairs(held.byPid) do
    it.entry = where[it.row]
    if it.entry then any = true else held.byPid[pid] = nil end
  end
  if not any then return false end
  local now = cup.scoring
  cup.scoring = held.scoring
  local done, err = pcall(cupFillRace, raceClassification(), held.byPid)
  cup.scoring = now
  if not done then error(err, 0) end
  return true
end
function M.save() saveCupToDisk() end

-- A derby ended: one round on the derby side. `classification` is the winner,
-- anyone still running, then the eliminated, last out first. Unlike a race,
-- EVERYBODY in it scores (elimination is how a derby ends). Only a real
-- survivor is 'winner': a derby can end with nobody alive.
local function cupScoreDerby(classification, info)
  if cup.round >= MAX_CUP_ROUNDS then
    print('[PhoenixRM] Cup: round limit reached (' .. MAX_CUP_ROUNDS .. '), not scoring')
    return
  end
  local round = cup.round + 1
  local winnerPid = nil
  for _, rec in ipairs(classification) do
    if rec.status == 'winner' then winnerPid = rec.id; break end
  end

  local scored, byPid = 0, {}
  for i, rec in ipairs(classification) do
    local entry = cupEntryFor(rec)
    if entry then
      local row = {
        kind    = 'derby',
        round   = round,
        racePos = i,
        racePts = cupPointsFor(cup.scoring.derby, i),
        bonus   = {},
        status  = rec.status == 'winner' and 'winner'
          or (rec.status == 'alive' and 'survived' or 'eliminated'),
      }
      entry.rounds[#entry.rounds + 1] = row
      -- `classified` is the fastest-lap rule's (a race concept): true here.
      byPid[rec.id] = { entry = entry, row = row, classified = true }
      scored = scored + 1
    end
  end

  -- A derby decided on points may be won by a car that was out: the Last Man
  -- Standing bonus is still the survivor's (false: nobody survived).
  local standing = winnerPid
  if info and info.lastStanding ~= nil then standing = info.lastStanding or nil end
  cupAwardBonuses('derby', { winnerPid = standing, duration = info and info.duration }, byPid)

  cup.round = round
  -- Held qualifying points belong to a RACE round: a derby leaves them.
  saveCupToDisk()

  local standings = cupStandings()
  local leader = standings[1]
  print(string.format('[PhoenixRM] Cup "%s" round %d (derby) scored for %d driver(s)',
    cup.name ~= '' and cup.name or 'unnamed', round, scored))
  if leader then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Cup round %d (derby) scored: %s leads on %d point%s.',
      round, leader.name, leader.total, leader.total == 1 and '' or 's'))
  end
  -- The round this derby banked, for the results file about to be written.
  return round
end

-- A drag tournament ended: the only place a drag round is banked. Every entrant
-- scores, as with a derby, from the order the ladder handed over.
local function cupScoreDrag(classification, info)
  if cup.round >= MAX_CUP_ROUNDS then
    print('[PhoenixRM] Cup: round limit reached (' .. MAX_CUP_ROUNDS .. '), not scoring')
    return
  end
  local round = cup.round + 1
  -- The ladder calls its winner `champion`, a derby `winner`: both accepted. An
  -- entrant who has left has no id, and is known by their own row instead.
  local winner = nil
  for _, rec in ipairs(classification) do
    if rec.status == 'champion' or rec.status == 'winner' then
      winner = rec
      break
    end
  end

  local scored, byPid = 0, {}
  for i, rec in ipairs(classification) do
    local entry = cupEntryFor(rec)
    if entry then
      local row = {
        kind    = 'drag',
        round   = round,
        racePos = i,
        racePts = cupPointsFor(cup.scoring.drag, i),
        bonus   = {},
        -- 'winner' is the ladder taken, not the top of a half-run order. The ROW
        -- says 'winner' either way: cupEntryTotals counts on that word.
        status  = rec == winner and 'winner' or 'out',
      }
      entry.rounds[#entry.rounds + 1] = row
      -- `classified` is the fastest-lap rule's (a race concept): true here.
      byPid[rec.id or rec] = { entry = entry, row = row, classified = true }
      scored = scored + 1
    end
  end

  cupAwardBonuses('drag', {
    winnerPid = winner and (winner.id or winner),
    -- The meeting's quickest single pass, often not the winner's.
    lowETPid  = info and info.lowETPid,
  }, byPid)

  cup.round = round
  -- Held qualifying points belong to a RACE round: a ladder leaves them.
  saveCupToDisk()

  local standings = cupStandings()
  local leader = standings[1]
  print(string.format('[PhoenixRM] Cup "%s" round %d (drag) scored for %d driver(s)',
    cup.name ~= '' and cup.name or 'unnamed', round, scored))
  if leader then
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] Cup round %d (drag) scored: %s leads on %d point%s.',
      round, leader.name, leader.total, leader.total == 1 and '' or 's'))
  end
  return round
end

-- THE entry points, filling the forward declarations. Returns the round a RACE
-- banked, for the results file; qualifying (held, not banked), a cup that is
-- off and one at its round cap return nil.
function M.onSessionComplete(kind)
  if not M.get().enabled then return nil end
  if kind == 'quali' then
    cupScoreQuali()
    return nil
  end
  return cupScoreRace()
end

-- The round just banked, as results-file lines; the one call that READS the
-- cup, after the classification is final. `round` is handed down rather than
-- read from cup.round: at the round cap they differ, and this would print the
-- PREVIOUS event's points. nil when there is nothing to say.
function M.resultsLines(round, banked)
  -- A corrected result keeps its cup lines though the cup was paused since.
  if not round or not (M.get().enabled or race.standIn) then return nil end
  local scoring = banked and banked.scoring or cup.scoring

  -- What each driver scored THIS round, keyed by entry.
  local roundBy, anyRow = {}, false
  for _, e in ipairs(cup.entries) do
    for _, r in ipairs(e.rounds) do
      if r.round == round then
        roundBy[e.entryId] = r
        anyRow = true
        break
      end
    end
  end
  if not anyRow then return nil end

  local lines = {}
  local function add(s) lines[#lines + 1] = s end
  local function bonusOf(r)
    local n = 0
    for _, b in ipairs(CUP_BONUSES) do n = n + (tonumber(r.bonus and r.bonus[b.key]) or 0) end
    return n
  end

  -- The Hits column, only in a round that paid some.
  local hitCol = false
  for _, r in pairs(roundBy) do hitCol = hitCol or tonumber(r.hitPts) ~= nil end
  local function hits(v) return hitCol and string.format('%-6s ', v) or '' end

  local preset = cupPresetByKey(scoring.preset)
  add('')
  add(string.format('--- CUP: %s (round %d) ---',
    cup.name ~= '' and cup.name or 'unnamed cup', round))
  add(string.format(' Scoring: %s to P%d%s | DNF: %s',
    preset and preset.label or 'custom', #scoring.race,
    #scoring.quali > 0 and (', qualifying to P' .. #scoring.quali) or '',
    scoring.dnfScoring))
  -- One table, in championship order: today's points and where they leave you.
  -- As of this round: another may have been banked, and drivers entered, since
  -- (review.lua).
  local standings = cupStandings(round, banked and banked.entries)
  add(string.format('%-5s %-22s %-6s %-6s %-6s %s%-7s %s',
    'Pos', 'Driver', 'Race', 'Quali', 'Bonus', hits('Hits'), 'Round', 'Total'))
  for _, s in ipairs(standings) do
    local r = roundBy[s.entryId]
    local racePts  = r and (tonumber(r.racePts) or 0) or 0
    local qualiPts = r and (tonumber(r.qualiPts) or 0) or 0
    local bonusPts = r and bonusOf(r) or 0
    local hitPts   = r and (tonumber(r.hitPts) or 0) or 0
    local roundPts = racePts + qualiPts + bonusPts + hitPts
    -- Dashes for a driver not in this round: absent is not zero.
    add(string.format('P%-4d %-22s %-6s %-6s %-6s %s%-7s %d',
      s.pos, s.name,
      r and tostring(racePts)  or '-',
      r and tostring(qualiPts) or '-',
      r and tostring(bonusPts) or '-',
      hits(r and tostring(hitPts) or '-'),
      r and tostring(roundPts) or '-',
      s.total))
  end
  -- Which bonuses were paid, and to whom (a "+2" does not say what for).
  local paid = {}
  for _, b in ipairs(CUP_BONUSES) do
    for _, e in ipairs(cup.entries) do
      local r = roundBy[e.entryId]
      local worth = r and tonumber(r.bonus and r.bonus[b.key]) or nil
      if worth and worth > 0 then
        paid[#paid + 1] = string.format(' %s: %s (+%d)', b.label, e.name, worth)
      end
    end
  end
  if #paid > 0 then
    add('')
    add(' BONUSES THIS ROUND')
    for _, l in ipairs(paid) do add(l) end
  end
  -- Adjustments are listed, or the totals cannot be checked.
  local adjusted = {}
  for _, s in ipairs(standings) do
    if (s.adjustPts or 0) ~= 0 then
      adjusted[#adjusted + 1] = string.format(' %s: %+d (manual adjustment%s)',
        s.name, s.adjustPts, #(s.adjustments or {}) == 1 and '' or 's')
    end
  end
  if #adjusted > 0 then
    add('')
    add(' ADJUSTMENTS INCLUDED IN THE TOTALS')
    for _, l in ipairs(adjusted) do add(l) end
  end
  return lines
end

-- The round a derby banked, as M.onSessionComplete; nil when nothing scored.
function M.onDerbyComplete(classification, info)
  if not M.get().enabled then return nil end
  -- An empty derby table means derbies do not count in THIS cup: no round and
  -- no derby bonus either (as qualifying).
  if #cup.scoring.derby == 0 then return nil end
  if type(classification) ~= 'table' or #classification == 0 then return nil end
  return cupScoreDerby(classification, info)
end

-- The same for a drag tournament: an empty drag table pays no round and no
-- drag bonus.
function M.onDragComplete(classification, info)
  if not M.get().enabled then return nil end
  if #cup.scoring.drag == 0 then return nil end
  if type(classification) ~= 'table' or #classification == 0 then return nil end
  return cupScoreDrag(classification, info)
end

-- Fold one cup entry into another (roster.lua's merge): a provisional entry
-- turned out to be a named driver. Rounds are appended, not merged; an admin can
-- see and drop a duplicate. Held qualifying points are keyed by entry, so they
-- are repointed too, or the driver qualified for nothing.
local function cupRepointPending(fromId, toId)
  for _, q in ipairs(cup.pendingQuali) do
    if q.entryId == fromId then q.entryId = toId end
  end
end

function M.absorbEntry(fromId, toId)
  M.get()
  local from = cupFindEntry(fromId)
  if not from then return false end
  local into = cupFindEntry(toId)
  if not into then
    -- Nothing to merge into: the entry just changes hands.
    from.entryId = toId
    cupRepointPending(fromId, toId)
    saveCupToDisk()
    return true
  end
  for _, r in ipairs(from.rounds) do into.rounds[#into.rounds + 1] = r end
  for _, a in ipairs(from.adjustments) do into.adjustments[#into.adjustments + 1] = a end
  cupRepointPending(fromId, toId)
  for i = #cup.entries, 1, -1 do
    if cup.entries[i].entryId == fromId then table.remove(cup.entries, i) end
  end
  print(string.format('[PhoenixRM] Cup: %d round(s) and %d adjustment(s) moved to "%s"',
    #from.rounds, #from.adjustments, into.name))
  saveCupToDisk()
  return true
end

-- ---------------------------------------------------------------------------
-- Manual adjustments
-- ---------------------------------------------------------------------------
-- Corrections by hand ("minus five, track limits"), kept as a LEDGER beside the
-- earned points, never folded in, each with its reason, author and time.
-- Removing one deletes it: a mistake is not an event.
local MAX_ADJUST      = 9999
local MAX_ADJUST_NOTE = 60

local function cupCleanNote(raw)
  local s = tostring(raw or ''):gsub('%s+', ' '):gsub('^%s', ''):gsub('%s$', '')
  -- The display names' character class: this reaches the results export.
  s = s:gsub('[^%w %-%_%.%,%:%(%)/]', '')
  return s:sub(1, MAX_ADJUST_NOTE)
end

-- ---------------------------------------------------------------------------
-- Admin events
-- ---------------------------------------------------------------------------
local function installHandlers()
  function RM_onCupRequestState(pid)
    M.broadcast(pid)
  end

  function RM_onCupSetEnabled(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    M.get().enabled = data.enabled == true or data.enabled == 1
    saveCupToDisk()
    print('[PhoenixRM] Cup points ' .. (cup.enabled and 'ENABLED' or 'disabled')
      .. ' by ' .. (MP.GetPlayerName(pid) or pid))
  end

  -- Start a NEW cup, clearing the old one (hence separate from enabling it).
  function RM_onCupStart(pid, rawData)
    if not requireAuth(pid) then return end
    local name = decodeString(rawData, 'name') or ''
    name = name:gsub('%s+', ' '):gsub('^%s', ''):gsub('%s$', ''):sub(1, MAX_CUP_NAME)
    if name:find('[^%w %-%_%.]') then
      MP.SendChatMessage(pid, '[PhoenixRM] No cup started: its name can use letters, '
        .. 'digits, spaces and - _ . only.')
      return
    end
    M.get()
    -- Over a paused cup this discards it, as End Cup does.
    if not cupLetGo(pid) then return end
    cup.name    = name
    cup.round   = 0
    cup.entries = {}
    cup.pendingQuali = {}
    cup.enabled = true
    saveCupToDisk()
    MP.SendChatMessage(-1, '[PhoenixRM] Cup started: '
      .. (name ~= '' and name or 'unnamed') .. '. Points now count across races.')
    print('[PhoenixRM] Cup "' .. name .. '" started by ' .. (MP.GetPlayerName(pid) or pid))
  end

  -- End the cup and clear its points, kept in cups/ first (cupLetGo). The roster
  -- stays (names are not cup property).
  function RM_onCupReset(pid)
    if not requireAuth(pid) then return end
    M.get()
    if not cupLetGo(pid) then return end
    local was, rounds = cup.name, cup.round
    cup.enabled = false
    cup.name    = ''
    cup.round   = 0
    cup.entries = {}
    cup.pendingQuali = {}
    saveCupToDisk()
    MP.SendChatMessage(-1, '[PhoenixRM] Cup ended and standings cleared.')
    print(string.format('[PhoenixRM] Cup "%s" (%d round(s)) reset by %s',
      was ~= '' and was or 'unnamed', rounds, MP.GetPlayerName(pid) or pid))
  end

  -- Load a preset into a points table; `target` defaults to the race table.
  function RM_onCupSetPreset(pid, rawData)
    if not requireAuth(pid) then return end
    local key = decodeString(rawData, 'preset')
    local preset = key and cupAnyPresetByKey(key)
    if not preset then
      print('[PhoenixRM] Unknown cup scoring preset: ' .. tostring(key))
      return
    end
    local sent = decodeString(rawData, 'target')
    local target = (sent == 'derby' or sent == 'drag') and sent or 'race'
    M.get()
    if target == 'drag' then
      cup.scoring.dragPreset = preset.key
      cup.scoring.drag = cupCopyTable(preset.race)
    elseif target == 'derby' then
      cup.scoring.derbyPreset = preset.key
      cup.scoring.derby = cupCopyTable(preset.race)
    else
      cup.scoring.preset = preset.key
      cup.scoring.race = cupCopyTable(preset.race)
    end
    saveCupToDisk()
    print('[PhoenixRM] Cup ' .. target .. ' scoring preset "' .. preset.label
      .. '" applied by ' .. (MP.GetPlayerName(pid) or pid))
  end

  -- Save the RACE table as a named system, outliving the cup. One table only: a
  -- bundle would need a format and a merge rule.
  function RM_onCupSavePreset(pid, rawData)
    if not requireAuth(pid) then return end
    local name = decodeString(rawData, 'name')
    if type(name) ~= 'string' then return end
    name = name:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
    if name == '' then
      MP.SendChatMessage(pid, '[PhoenixRM] A saved scoring system needs a name.')
      return
    end
    -- The cup name's rule. A moderator can save one, and the key is spliced into
    -- Lua in every admin's panel: luaStr escapes it there, this keeps it plain.
    if name:find('[^%w %-%_%.]') then
      MP.SendChatMessage(pid, '[PhoenixRM] A scoring system name can use letters, '
        .. 'digits, spaces and - _ . only.')
      return
    end
    if #name > MAX_PRESET_NAME then name = name:sub(1, MAX_PRESET_NAME) end
    M.get()
    if #cup.scoring.race == 0 then
      MP.SendChatMessage(pid, '[PhoenixRM] There is nothing to save: the race points table is empty.')
      return
    end
    -- Namespaced: a saved system cannot shadow a built-in key.
    local key = 'saved:' .. name:lower()
    local entry = { key = key, label = name, race = cupCopyTable(cup.scoring.race) }
    local replaced = false
    for i, existing in ipairs(cup.savedPresets) do
      if existing.key == key then cup.savedPresets[i] = entry; replaced = true; break end
    end
    if not replaced then
      if #cup.savedPresets >= MAX_SAVED_PRESETS then
        MP.SendChatMessage(pid, '[PhoenixRM] Too many saved scoring systems; delete one first.')
        return
      end
      cup.savedPresets[#cup.savedPresets + 1] = entry
    end
    saveCupToDisk()
    local msg = string.format('[PhoenixRM] Scoring system "%s" %s by %s (%d position%s deep)',
      name, replaced and 'updated' or 'saved', MP.GetPlayerName(pid) or pid,
      #entry.race, #entry.race == 1 and '' or 's')
    MP.SendChatMessage(-1, msg)
    print(msg)
  end

  -- Delete a saved system; a built-in says so rather than doing nothing.
  function RM_onCupDeletePreset(pid, rawData)
    if not requireAuth(pid) then return end
    local key = decodeString(rawData, 'preset')
    if type(key) ~= 'string' or key == '' then return end
    M.get()
    for i, p in ipairs(cup.savedPresets) do
      if p.key == key then
        table.remove(cup.savedPresets, i)
        saveCupToDisk()
        print('[PhoenixRM] Saved scoring system "' .. p.label .. '" deleted by '
          .. (MP.GetPlayerName(pid) or pid))
        return
      end
    end
    MP.SendChatMessage(pid, '[PhoenixRM] That scoring system is built in and cannot be deleted.')
  end

  -- Custom scoring: every field optional, a present one replaced outright.
  function RM_onCupSetScoring(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    M.get()
    local touched = false
    if type(data.race) == 'table' then
      cup.scoring.race = cupSanitizeTable(data.race)
      -- Hand-edited: no longer a preset, so the UI does not name one over it.
      cup.scoring.preset = 'custom'
      touched = true
    end
    if type(data.derby) == 'table' then
      cup.scoring.derby = cupSanitizeTable(data.derby)
      cup.scoring.derbyPreset = 'custom'
      touched = true
    end
    if type(data.drag) == 'table' then
      cup.scoring.drag = cupSanitizeTable(data.drag)
      cup.scoring.dragPreset = 'custom'
      touched = true
    end
    if type(data.quali) == 'table' then
      cup.scoring.quali = cupSanitizeTable(data.quali)
      touched = true
    end
    if type(data.bonus) == 'table' then
      for _, b in ipairs(CUP_BONUSES) do
        local v = data.bonus[b.key]
        if v ~= nil then
          local n = math.floor(tonumber(v) or 0)
          if n < 0 then n = 0 elseif n > MAX_CUP_POINTS then n = MAX_CUP_POINTS end
          cup.scoring.bonus[b.key] = n
        end
      end
      touched = true
    end
    if data.fastestLapRequiresFinish ~= nil then
      cup.scoring.fastestLapRequiresFinish =
        data.fastestLapRequiresFinish == true or data.fastestLapRequiresFinish == 1
      touched = true
    end
    if data.dnfScoring ~= nil then
      local mode = tostring(data.dnfScoring)
      if mode == 'none' or mode == 'classified' or mode == 'held' then
        cup.scoring.dnfScoring = mode
        touched = true
      end
    end
    if not touched then return end
    saveCupToDisk()
    print('[PhoenixRM] Cup scoring updated by ' .. (MP.GetPlayerName(pid) or pid)
      .. ' (race ' .. #cup.scoring.race .. ' deep, derby '
      .. (#cup.scoring.derby > 0 and (#cup.scoring.derby .. ' deep') or 'off')
      .. ', drag '
      .. (#cup.scoring.drag > 0 and (#cup.scoring.drag .. ' deep') or 'off')
      .. ', quali '
      .. (#cup.scoring.quali > 0 and (#cup.scoring.quali .. ' deep') or 'off') .. ')')
  end

  -- Delete a roster entry and the cup's record of it (stale placeholders).
  function RM_onCupForgetDriver(pid, rawData)
    if not requireAuth(pid) then return end
    local entryId = decodeNumber(rawData, 'entryId')
    if not entryId then return end
    entryId = math.floor(entryId)
    if roster.forget(entryId) then
      M.get()
      for i = #cup.entries, 1, -1 do
        if cup.entries[i].entryId == entryId then table.remove(cup.entries, i) end
      end
      saveCupToDisk()
      broadcastState()
      print('[PhoenixRM] Roster: entry ' .. entryId .. ' forgotten by '
        .. (MP.GetPlayerName(pid) or pid))
    end
  end

  -- Adjust one driver's total by cup entry id (the driver, not a session id).
  function RM_onCupAdjust(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    M.get()
    if not cup.enabled then
      print('[PhoenixRM] Cup adjustment ignored: no cup is running')
      return
    end
    local entryId = tonumber(data.entryId)
    local delta   = tonumber(data.delta)
    if not entryId or not delta then return end
    delta = math.floor(delta)
    if delta == 0 then return end
    if delta > MAX_ADJUST then delta = MAX_ADJUST end
    if delta < -MAX_ADJUST then delta = -MAX_ADJUST end
    local entry = cupFindEntry(math.floor(entryId))
    if not entry then
      print('[PhoenixRM] Cup adjustment ignored: no entry ' .. tostring(entryId))
      return
    end
    entry.adjustments[#entry.adjustments + 1] = {
      delta  = delta,
      reason = cupCleanNote(data.reason),
      by     = MP.GetPlayerName(pid) or ('Player ' .. tostring(pid)),
      at     = os.time(),
    }
    saveCupToDisk()
    local msg = string.format('[PhoenixRM] Cup: %s %s%d point%s%s',
      entry.name, delta > 0 and '+' or '', delta,
      (delta == 1 or delta == -1) and '' or 's',
      cupCleanNote(data.reason) ~= '' and (': ' .. cupCleanNote(data.reason)) or '')
    MP.SendChatMessage(-1, msg)
    print(msg .. ' (by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
  end

  -- Remove one adjustment from a driver's ledger, by its index in that ledger.
  function RM_onCupRemoveAdjust(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    M.get()
    local entry = cupFindEntry(math.floor(tonumber(data.entryId) or -1))
    local index = math.floor(tonumber(data.index) or 0)
    if not entry or index < 1 or index > #entry.adjustments then return end
    local removed = table.remove(entry.adjustments, index)
    saveCupToDisk()
    print(string.format('[PhoenixRM] Cup: adjustment of %+d removed from %s by %s',
      removed.delta or 0, entry.name, MP.GetPlayerName(pid) or pid))
  end

  -- Drop a whole round from a driver's record, to rerun a wrongly scored race.
  -- The round COUNT stays: the event took place.
  function RM_onCupDropRound(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    M.get()
    local entry = cupFindEntry(math.floor(tonumber(data.entryId) or -1))
    local round = math.floor(tonumber(data.round) or 0)
    if not entry or round < 1 then return end
    local dropped = 0
    for i = #entry.rounds, 1, -1 do
      if tonumber(entry.rounds[i].round) == round then
        table.remove(entry.rounds, i)
        dropped = dropped + 1
      end
    end
    if dropped == 0 then return end
    saveCupToDisk()
    print(string.format('[PhoenixRM] Cup: round %d dropped from %s by %s',
      round, entry.name, MP.GetPlayerName(pid) or pid))
  end
end

-- ---------------------------------------------------------------------------
-- Boot
-- ---------------------------------------------------------------------------
-- Started empty each time: BeamMP reloads main.lua and keeps this module.
function M.init(h)
  race, players, authenticatedPlayers = h.race, h.players, h.authenticatedPlayers
  roster, RM_PROTOCOL = h.roster, h.RM_PROTOCOL
  adminPayload, broadcastState = h.adminPayload, h.broadcastState
  decodeNumber, decodeString = h.decodeNumber, h.decodeString
  ensureLayoutsDir, makeDirectory = h.ensureDir, h.makeDirectory
  jsonParse, jsonStringify = h.jsonParse, h.jsonStringify
  raceClassification, sessionAwards = h.raceClassification, h.sessionAwards
  requireAuth, requireFull = h.requireAuth, h.requireFull
  CUP_FILE, CUPS_DIR = h.DATA_DIR .. '/cup.json', h.DATA_DIR .. '/cups'
  cup, cupLoaded = emptyCup(), false
  installHandlers()
end

return M
