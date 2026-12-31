-- PhoenixRM: THE DRIVER ROSTER, the display names an admin has given out, which is
-- what cup points follow. A guest is reattached only by an admin (assigning, or
-- typing the name again: applyAlias lands here). A logged-in player's entry also
-- keeps their BeamMP account id, which a guest never has, so that account is
-- reattached on join. Touches no race state.
--
-- NOTHING GLOBAL AT FILE SCOPE: the RM_* handlers come from init().

local M = {}

-- main.lua's, from init(). `cup` is cup.lua: binding a connection to a real
-- driver hands over the rounds its provisional entry had scored.
local race, players, cup
local accountOf, adminPayload, aliasInUse, broadcastState, ensureDir
local jsonParse, jsonStringify, rememberIdentity, sanitizeAlias
local ROSTER_FILE

local MAX_ROSTER_ENTRIES = 200

-- Declared ahead of M.remember, which merges through it.
local rosterAbsorb

-- lazy-loaded array of { id, name, guest, provisional, account }. `guest` is
-- the name last seen on the entry, for the admin; `account` the BeamMP account
-- id it is recognized by (nil for a guest).
local roster       = nil
local rosterNextId = 1     -- persisted, so an id is never reused after a restart
-- [pid] = entry id. Runtime only: a binding is about a LIVE connection, and a
-- restored one would hand a name to whoever inherited the id.
local rosterBound  = {}

local function loadRosterFromDisk()
  local f = io.open(ROSTER_FILE, 'r')
  if not f then return {} end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' or type(data.entries) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. ROSTER_FILE .. ', starting with an empty roster')
    return {}
  end
  local out = {}
  local highest = 0
  for _, e in ipairs(data.entries) do
    local id = tonumber(e and e.id)
    if id and type(e.name) == 'string' and e.name ~= '' then
      out[#out + 1] = {
        id    = math.floor(id),
        name  = e.name,
        guest = (type(e.guest) == 'string' and e.guest ~= '') and e.guest or nil,
        -- Kept: rosterAbsorb only merges a provisional entry.
        provisional = e.provisional == true,
        account = (e.account ~= nil and tostring(e.account) ~= '')
          and tostring(e.account) or nil,
      }
      if id > highest then highest = math.floor(id) end
    end
  end
  rosterNextId = math.max(tonumber(data.nextId) or 0, highest + 1)
  return out
end

function M.all()
  if not roster then
    roster = loadRosterFromDisk()
  end
  return roster
end

local function saveRosterToDisk()
  ensureDir()
  local f, ferr = io.open(ROSTER_FILE, 'w')
  if not f then
    print('[PhoenixRM] Could not write ' .. ROSTER_FILE .. ': ' .. tostring(ferr))
    return false
  end
  f:write(jsonStringify({ version = 1, nextId = rosterNextId, entries = M.all() }))
  f:close()
  return true
end

local function rosterById(id)
  if not id then return nil end
  for _, e in ipairs(M.all()) do
    if e.id == id then return e end
  end
  return nil
end

-- Case-insensitive: a retyped name need not match the capitalisation. A named
-- entry wins over a placeholder: a placeholder is named after the player's
-- BeamMP name, which can be the same as the league name an admin typed.
function M.byName(name)
  if type(name) ~= 'string' then return nil end
  local lower = name:lower()
  local placeholder = nil
  for _, e in ipairs(M.all()) do
    if e.name:lower() == lower then
      if not e.provisional then return e end
      placeholder = placeholder or e
    end
  end
  return placeholder
end

function M.byAccount(account)
  if not account then return nil end
  for _, e in ipairs(M.all()) do
    if e.account == account then return e end
  end
  return nil
end

-- Does whoever holds this record's id right now own it? A departed driver is
-- still scored, and a recycled id belongs to somebody else.
local function isLive(rec)
  return rec ~= nil and rec.id ~= nil and MP.GetPlayerName(rec.id) == rec.name
end

-- A record's account: read at join, else from BeamMP while the record is live.
function M.accountFor(rec)
  if not rec then return nil end
  -- An AI driver comes back as a new player each time: they go by their name, which no
  -- account looks like.
  if rec.bot then return 'ai:' .. rec.name:lower() end
  if rec.account then return rec.account end
  if not isLive(rec) then return nil end
  rec.account = accountOf(rec.id)
  return rec.account
end

-- Tie an entry to this connection's account. One entry per account: a
-- placeholder already holding it is merged in, a named one lets go (an admin
-- just said otherwise).
local function rosterLinkAccount(entry, rec)
  local account = M.accountFor(rec)
  if not entry or not account or entry.account == account then return end
  local holders = {}
  for _, e in ipairs(M.all()) do
    if e.account == account and e.id ~= entry.id then holders[#holders + 1] = e end
  end
  for _, e in ipairs(holders) do
    if not rosterAbsorb(e, entry) then
      e.account = nil
      print(string.format('[PhoenixRM] Roster: account of %s moved from "%s" to "%s"',
        rec.name, e.name, entry.name))
    end
  end
  if entry.account then
    print(string.format('[PhoenixRM] Roster: "%s" is now recognized by the account of %s',
      entry.name, rec.name))
  end
  entry.account = account
end

-- Is this entry already claimed by somebody else who is connected right now? A
-- driver named after they had gone is bound too, and holds it against nobody.
local function rosterClaimedBy(entryId, exceptPid)
  for pid, id in pairs(rosterBound) do
    if id == entryId and pid ~= exceptPid and (not players[pid] or isLive(players[pid])) then return pid end
  end
  return nil
end

function M.entryFor(rec)
  if not rec then return nil end
  -- A derby's own record keeps the id its driver left on: not once it, and the
  -- binding with it, are somebody else's.
  local owner = rec.id and players[rec.id]
  if owner and owner.name ~= rec.name then return nil end
  return rosterById(rosterBound[rec.id])
end

-- rosterClaimedBy, except a claim by the same BeamMP account: a driver who
-- dropped and rejoined on a new id is still that driver.
local function rosterHeldAgainst(entryId, rec)
  local pid = rosterClaimedBy(entryId, rec.id)
  if pid == nil then return nil end
  local account, other = M.accountFor(rec), players[pid]
  if account and other and (other.bot and M.accountFor(other) or other.account) == account then return nil end
  return pid
end

-- disown: an admin said this connection is not that driver, so its account
-- stops being recognized too. A disconnect is not that.
function M.unbind(pid, disown)
  if pid == nil then return end
  local entry = disown and rosterById(rosterBound[pid]) or nil
  rosterBound[pid] = nil
  local rec = players[pid]
  if entry and entry.account and rec and entry.account == M.accountFor(rec) then
    entry.account = nil
    saveRosterToDisk()
    print(string.format('[PhoenixRM] Roster: "%s" no longer recognizes %s',
      entry.name, rec.name))
  end
end

-- A driver was given a display name:
--   1. the name is in the roster: bind to THAT entry (a reconnect gets its
--      points back);
--   2. this connection is bound under another name: rename it (points stay);
--   3. neither: a new entry.
function M.remember(rec)
  if not rec or not rec.alias then return nil end
  local list  = M.all()
  local named = M.byName(rec.alias)
  local bound = rosterById(rosterBound[rec.id])
  local entry
  if named then
    if bound and bound.id ~= named.id then
      print(string.format('[PhoenixRM] Roster: %s re-bound from "%s" to the existing entry "%s"',
        rec.name, bound.name, named.name))
      -- Their provisional points move with them.
      rosterAbsorb(bound, named)
    end
    -- The spelling just typed is the one kept.
    named.name = rec.alias
    entry = named
  elseif bound then
    print(string.format('[PhoenixRM] Roster: entry "%s" renamed to "%s"', bound.name, rec.alias))
    bound.name = rec.alias
    entry = bound
  else
    if #list >= MAX_ROSTER_ENTRIES then
      print('[PhoenixRM] Roster full (' .. MAX_ROSTER_ENTRIES .. ' entries): "'
        .. rec.alias .. '" not saved. Reset the cup or prune the roster.')
      return nil
    end
    entry = { id = rosterNextId, name = rec.alias }
    rosterNextId = rosterNextId + 1
    list[#list + 1] = entry
    print(string.format('[PhoenixRM] Roster: new entry #%d "%s"', entry.id, entry.name))
  end
  entry.provisional = nil
  -- For the admin's eyes only, never matched on (see M.ensure).
  entry.guest = rec.name
  rosterLinkAccount(entry, rec)
  rosterBound[rec.id] = entry.id
  saveRosterToDisk()
  return entry
end

-- Move a PROVISIONAL entry's points onto the entry it turned out to be, then
-- retire it. Never two named entries: they are two drivers.
rosterAbsorb = function (from, into)
  if not from or not into or from.id == into.id then return false end
  if not from.provisional then return false end
  cup.absorbEntry(from.id, into.id)
  local list = M.all()
  for i = #list, 1, -1 do
    if list[i].id == from.id then table.remove(list, i) end
  end
  for pid, id in pairs(rosterBound) do
    if id == from.id then rosterBound[pid] = into.id end
  end
  print(string.format('[PhoenixRM] Roster: provisional entry "%s" merged into "%s"',
    from.name, into.name))
  return true
end

-- Bind a connected driver to a roster entry: THE "this player is that driver"
-- control. Refuses with a reason rather than guess (a season of points moves).
function M.bindTo(rec, entryId)
  if not rec then return false, 'That driver is no longer on the server.' end
  local entry = rosterById(entryId)
  if not entry then return false, 'No such driver in the roster.' end
  local heldBy = rosterClaimedBy(entry.id, rec.id)
  if heldBy then
    local other = players[heldBy]
    return false, '"' .. entry.name .. '" is already assigned to '
      .. (other and other.name or ('player ' .. tostring(heldBy)))
      .. ': unassign them first.'
  end
  rec = race.giveName(rec, entry.name, M.accountFor(rec))
  if not rec then
    return false, 'The name "' .. entry.name .. '" is in use by somebody else on the server.'
  end
  local previous = rosterById(rosterBound[rec.id])
  if previous and previous.id ~= entry.id then
    rosterAbsorb(previous, entry)
  end
  entry.guest = rec.name
  rosterLinkAccount(entry, rec)
  rosterBound[rec.id] = entry.id
  rememberIdentity(rec)
  saveRosterToDisk()
  print(string.format('[PhoenixRM] Roster: %s bound to "%s"', rec.name, entry.name))
  return true, rec.name .. ' is now racing as "' .. entry.name .. '".'
end

-- Delete an entry (names only; the cup removes its own side).
function M.forget(entryId)
  local list = M.all()
  for i = #list, 1, -1 do
    if list[i].id == entryId then
      local gone = table.remove(list, i)
      for pid, id in pairs(rosterBound) do
        if id == entryId then
          rosterBound[pid] = nil
          local rec = players[pid]
          if rec then rec.alias = nil; rememberIdentity(rec) end
        end
      end
      saveRosterToDisk()
      print('[PhoenixRM] Roster: entry "' .. gone.name .. '" forgotten')
      return true
    end
  end
  return false
end

-- The roster for the admin panel: entries, who is bound, which are provisional.
function M.list()
  local out = {}
  for i, e in ipairs(M.all()) do
    out[i] = {
      id = e.id, name = e.name, guest = e.guest,
      provisional = e.provisional == true,
      boundPid = rosterClaimedBy(e.id, nil),
      -- Recognized on join. The id itself stays on the server.
      linked = e.account ~= nil,
    }
  end
  table.sort(out, function (a, b)
    if a.provisional ~= b.provisional then return b.provisional end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

-- An AI driver's one entry. Before they had one, each time they came left another behind:
-- those are taken in. Nobody else's: a person's either has an account or another name.
local function aiEntry(rec)
  local account = M.accountFor(rec)
  local entry, left = M.byAccount(account), {}
  for _, e in ipairs(M.all()) do
    if e.provisional and not e.account and e.name == rec.name then left[#left + 1] = e end
  end
  for _, e in ipairs(left) do
    if entry then rosterAbsorb(e, entry) else entry, e.account = e, account end
  end
  return entry
end

-- The entry a driver is scored against, created PROVISIONAL if none (dropping an
-- unnamed driver's points would be worse than a "Guest_4471" line to rename).
-- Sets no alias.
function M.ensure(rec)
  if not rec then return nil end
  local entry = M.entryFor(rec)
  if entry then return entry end
  local list = M.all()

  -- Only the DISPLAY NAME or the BeamMP ACCOUNT may find an existing entry (a
  -- disconnected driver is unbound but still named when scored). The player's
  -- own name is never matched: a guest's is random per join and would merge
  -- strangers' seasons.
  entry = rec.alias and M.byName(rec.alias) or nil
  if entry and rosterHeldAgainst(entry.id, rec) then entry = nil end
  -- An unnamed logged-in driver keeps ONE placeholder, not one per join.
  local account = M.accountFor(rec)
  if not entry and account then
    entry = rec.bot and aiEntry(rec) or M.byAccount(account)
    if entry and rosterHeldAgainst(entry.id, rec) then entry = nil end
  end

  if not entry then
    -- A provisional entry of their own: a place to keep points, not a claim.
    if #list >= MAX_ROSTER_ENTRIES then
      print('[PhoenixRM] Roster full (' .. MAX_ROSTER_ENTRIES
        .. ' entries): ' .. rec.name .. ' could not be entered')
      return nil
    end
    entry = { id = rosterNextId, name = rec.name, provisional = true }
    -- Not taken from an entry somebody else holds: only an admin moves it.
    if account and not M.byAccount(account) then entry.account = account end
    rosterNextId = rosterNextId + 1
    list[#list + 1] = entry
    print(string.format(
      '[PhoenixRM] Roster: provisional entry #%d for %s (no display name set): '
        .. 'bind them to a driver to keep their points together',
      entry.id, entry.name))
  end
  entry.guest = rec.name
  -- A departed driver is scored but not bound: the binding would pass to the
  -- next connection given their id.
  if isLive(rec) then rosterBound[rec.id] = entry.id end
  saveRosterToDisk()
  return entry
end

-- The player's own name changed while they were here (RM_onPlayerRename). An entry nobody
-- named goes by it, points and all.
function M.renamed(rec, was)
  local entry = M.entryFor(rec)
  if not entry then return end
  if entry.provisional and entry.name == was then entry.name = rec.name end
  entry.guest = rec.name
  saveRosterToDisk()
end

-- A logged-in player whose account an admin bound before gets that driver back:
-- name, points, binding. Never a guest (no account), never an entry somebody
-- connected holds. The account is re-read: the id may be recycled.
function M.onJoin(rec)
  if not rec then return end
  rec.account = isLive(rec) and accountOf(rec.id) or nil
  -- Into the registry too: Start Quali and Reset rebuild every record from it.
  rememberIdentity(rec)
  -- The id's registry hands a name back on the same id and name, which an
  -- account repeats on every reconnect. It yields to whoever holds it now.
  if rec.alias and aliasInUse(rec.alias, rec.id, rec.account) then
    print(string.format('[PhoenixRM] Roster: %s rejoined without "%s": somebody else has it',
      rec.name, rec.alias))
    rec.alias = nil
    rememberIdentity(rec)
  end
  local entry = M.byAccount(M.accountFor(rec))
  if not entry or rosterBound[rec.id] == entry.id then return end
  local heldBy = rosterHeldAgainst(entry.id, rec)
  if heldBy then
    print(string.format('[PhoenixRM] Roster: %s not reattached to "%s": held by %s',
      rec.name, entry.name, tostring(players[heldBy] and players[heldBy].name or heldBy)))
    return
  end
  -- A placeholder is named after them already: no display name to set.
  if not entry.provisional then
    if aliasInUse(entry.name, rec.id, rec.account) then
      print(string.format('[PhoenixRM] Roster: %s reattached to "%s" without the name: '
        .. 'somebody else on the server is using it', rec.name, entry.name))
    else
      rec.alias = entry.name
    end
  end
  entry.guest = rec.name
  rosterBound[rec.id] = entry.id
  rememberIdentity(rec)
  saveRosterToDisk()
  print(string.format('[PhoenixRM] Roster: %s recognized as "%s" by BeamMP account',
    rec.name, entry.name))
end

-- ---------------------------------------------------------------------------
-- Boot
-- ---------------------------------------------------------------------------
local function installHandlers()
  -- Assign a connected player to a roster entry: how a driver gets their name and
  -- points back. An admin action, because BeamMP's guest names are random. For a
  -- logged-in player it also teaches the roster their account (M.onJoin).
  function RM_onCupBindDriver(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local target = tonumber(data.pid)
    local entryId = tonumber(data.entryId)
    if not target then return end
    local rec = players[math.floor(target)]
    if not rec then
      MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
        success = false, message = 'That driver is no longer on the server.' }))
      return
    end

    -- entryId 0 or absent unassigns: the entry and its points stay, the account
    -- link does not (or the next join would assign them straight back).
    if not entryId or entryId <= 0 then
      M.unbind(rec.id, true)
      rec.alias = nil
      rememberIdentity(rec)
      broadcastState()
      cup.broadcast()
      MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
        success = true, message = rec.name .. ' is unassigned.' }))
      print('[PhoenixRM] Roster: ' .. rec.name .. ' unassigned by '
        .. (MP.GetPlayerName(pid) or pid))
      return
    end

    local bound, msg = M.bindTo(rec, math.floor(entryId))
    if bound then
      broadcastState()
      cup.broadcast()
    end
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
      success = bound, message = msg }))
  end

  -- Add a driver who is not here: a league knows its entry list in advance. An
  -- UNBOUND entry, offered in the Cup panel and Display Names. Not provisional:
  -- an admin typed it.
  function RM_onRosterAdd(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local clean, why = sanitizeAlias(tostring(data.name or ''))
    if not clean then
      MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
        success = false, message = 'Name rejected: ' .. tostring(why) .. '.' }))
      return
    end
    local list = M.all()
    local existing = M.byName(clean)
    -- A placeholder does not block it: it carries a player's BeamMP name, which
    -- may be the league name, and only a connected player can rename it.
    if existing and not existing.provisional then
      MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
        success = false,
        message = '"' .. existing.name .. '" is already on the roster.' }))
      return
    end
    if #list >= MAX_ROSTER_ENTRIES then
      MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
        success = false,
        message = 'The roster is full (' .. MAX_ROSTER_ENTRIES .. ' drivers).' }))
      return
    end
    local entry = { id = rosterNextId, name = clean }
    rosterNextId = rosterNextId + 1
    list[#list + 1] = entry
    saveRosterToDisk()
    broadcastState()
    cup.broadcast()
    MP.TriggerClientEvent(pid, 'RM_AliasResult', Util.JsonEncode({
      success = true, message = '"' .. clean .. '" added to the roster.' }))
    print(string.format('[PhoenixRM] Roster: "%s" added by %s (entry #%d, %d on the roster)',
      clean, MP.GetPlayerName(pid) or pid, entry.id, #list))
  end
end

-- Started empty each time: BeamMP reloads main.lua and keeps this module.
function M.init(h)
  race, players, cup = h.race, h.players, h.cup
  accountOf, adminPayload, aliasInUse = h.accountOf, h.adminPayload, h.aliasInUse
  broadcastState, ensureDir = h.broadcastState, h.ensureDir
  jsonParse, jsonStringify = h.jsonParse, h.jsonStringify
  rememberIdentity, sanitizeAlias = h.rememberIdentity, h.sanitizeAlias
  ROSTER_FILE = h.DATA_DIR .. '/roster.json'
  roster, rosterNextId, rosterBound = nil, 1, {}
  installHandlers()
end

return M
