-- PhoenixRM: THE GARAGE LIST, the cars (and setups) a session allows. The server
-- cannot inspect vehicles, so the client sends its car's exact configuration as a
-- signature, and it is enforced twice:
--   1. onVehicleSpawn / onVehicleEdited: a MODEL not on the list ("jbm") is
--      cancelled before it exists for anyone.
--   2. RM_VehicleConfig: a signature not on the list has its car removed.
-- NOBODY IS EXEMPT: lists are built with Enforcing off, and an empty list never
-- enforces.
--
-- NOTHING GLOBAL AT FILE SCOPE: the RM_* handlers come from init().

local M = {}

-- main.lua's, from init().
local race, players, auth, RM_PROTOCOL
local adminPayload, broadcastState, decodeNumber, displayName, ensureLayoutsDir
local ensurePlayer, isAuthenticated, isEntrant, jsonParse, jsonStringify, listDirectory
local makeDirectory, pidKey, rememberIdentity, removeFile, requireAuth, sessionUnderWay
local GARAGE_FILE

local MAX_GARAGE_ENTRIES = 60
local MAX_SIG_LENGTH     = 4000
-- The stored car (parts and tuning) so any machine can spawn an entry, capped
-- on its encoded size (about 6 KB is typical) so a client cannot fill the disk.
local MAX_CFG_LENGTH     = 32000

-- A capture's configuration and its encoded length, or nil. Length 0 means
-- "not measured" and passes: a config that will not encode never reaches disk.
local function garageConfigOf(raw)
  if type(raw) ~= 'table' or type(raw.parts) ~= 'table' then return nil, 0 end
  if next(raw.parts) == nil then return nil, 0 end
  local ok, text = pcall(Util.JsonEncode, raw)
  if not ok then return nil, 0 end
  return raw, (type(text) == 'string') and #text or 0
end

local garage = {
  enforce = false,   -- master switch for the whole rule
  -- How much of a car is matched:
  --   'model'  the model only; parts, tuning and paint free
  --   'parts'  model + parts; tuning and paint free (the default)
  --   'strict' model + parts + tuning
  -- Several allowed builds of one car are several entries under Parts.
  mode    = 'parts',
  -- { { model, label, sig, partsSig, game, class, name, pc, cfg } }
  -- `class` lives on the CAR (GT3 is GT3 whoever drives it); none anywhere
  -- keeps every class rule inert. `game` is the BeamNG build captured on, so a
  -- rejection can blame an update that renamed parts.
  list    = {},
}
local garageLoaded = false

-- The three modes, and what each is called where people read it.
garage.MODE_LABEL = { model = 'Model', parts = 'Parts', strict = 'Strict' }
function garage.validMode(m)
  return garage.MODE_LABEL[m] and m or nil
end
function garage.modeLabel(m)
  return garage.MODE_LABEL[m] or 'Parts'
end

-- A display name beside the captured label; matching reads neither.
garage.MAX_NAME = 40
function garage.nameOf(e)
  return e.name or e.label
end

-- Control characters out, spaces collapsed, capped; nil for nothing left.
-- VALID UTF-8 ONLY: Util.JsonEncode throws on a broken byte.
function garage.cleanName(raw)
  if type(raw) ~= 'string' then return nil end
  local s = raw:gsub('%c', ' ')
  if not utf8.len(s) then s = s:gsub('[\128-\255]', '') end
  s = s:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
  if s == '' then return nil end
  if utf8.len(s) > garage.MAX_NAME then
    s = s:sub(1, utf8.offset(s, garage.MAX_NAME + 1) - 1):gsub(' $', '')
  end
  return s
end

local function loadGarageFromDisk()
  local f = io.open(GARAGE_FILE, 'r')
  if not f then return end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' then
    print('[PhoenixRM] Could not parse ' .. GARAGE_FILE .. ', starting with an empty garage')
    return
  end
  garage.enforce = data.enforce == true
  -- Anything unknown is 'parts', the default (an old file has no mode).
  garage.mode = garage.validMode(data.mode) or 'parts'
  garage.list = {}
  local derived = 0
  for _, e in ipairs(type(data.list) == 'table' and data.list or {}) do
    if type(e) == 'table' and type(e.sig) == 'string' and e.sig ~= '' then
      -- An entry from before the split has only the full signature; its parts
      -- half is the PREFIX before the LAST '|vars=' (greedy).
      local partsSig = e.partsSig
      if type(partsSig) ~= 'string' or partsSig == '' then
        partsSig = e.sig:match('^(.*)|vars=')
        if partsSig then derived = derived + 1 end
      end
      garage.list[#garage.list + 1] = {
        model    = tostring(e.model or '?'),
        label    = tostring(e.label or e.model or 'Vehicle'),
        name     = garage.cleanName(e.name),
        -- nil, not '', for unclassified.
        class    = (type(e.class) == 'string' and e.class ~= '') and e.class or nil,
        sig      = e.sig,
        -- nil only for a signature with no vars marker (none written by any
        -- release): it matches in strict mode only.
        partsSig = partsSig,
        game     = (type(e.game) == 'string' and e.game ~= '') and e.game or nil,
        pc       = (type(e.pc) == 'string' and e.pc ~= '') and e.pc or nil,
        -- The car itself; absent on old entries (the `pc` fallback).
        cfg      = (garageConfigOf(e.cfg)),
      }
    end
  end
  if derived > 0 then
    print('[PhoenixRM] Garage list: derived the parts signature for '
      .. derived .. ' entr' .. (derived == 1 and 'y' or 'ies') .. ' captured before '
      .. 'parts/tuning were split (no re-capture needed)')
  end
end

function M.get()
  if not garageLoaded then
    garageLoaded = true
    loadGarageFromDisk()
  end
  return garage
end

-- The compact view, cached until the garage changes (nil rebuilds).
local garageView = nil

-- The list goes out on its own event (RM_Garage), on a change and on request:
-- on every RM_Update it was half of each push at 60 cars. `seq` orders pushes
-- (a client drops an older one); `boot` tells a restarted server's seq apart.
garage.seq, garage.boot = 0, os.time()

function M.push(target)
  local v = M.snapshot()
  MP.TriggerClientEvent(target or -1, 'RM_Garage', Util.JsonEncode({
    rmProtocol = RM_PROTOCOL, boot = garage.boot, seq = garage.seq,
    garage = v.list, garageEnforce = v.enforce, garageMode = v.mode, garageSets = v.sets,
  }))
end

-- The list, the switch, the mode or the set names changed: rebuild, tell everyone.
function garage.changed()
  garageView = nil
  garage.seq = garage.seq + 1
  M.push(-1)
end

local function saveGarageToDisk()
  -- Persisting and announcing are one event.
  garage.changed()
  -- And the drivers are re-judged against the new list at once (clients only
  -- re-declare on their own change).
  M.rejudge()
  ensureLayoutsDir()
  local f, ferr = io.open(GARAGE_FILE, 'w')
  if not f then return false, tostring(ferr) end
  f:write(jsonStringify({
    -- v2 mode and partsSig, v3 class, v4 cfg, v5 name. Every older file loads.
    version = 5, enforce = M.get().enforce, mode = M.get().mode,
    list = M.get().list,
  }))
  f:close()
  return true
end

-- ---------------------------------------------------------------------------
-- NAMED GARAGE SETS: a series in a file
-- ---------------------------------------------------------------------------
-- The approved list saved under a name ("GT3", "Trucks") and loaded back. One
-- file per set, hand-editable and copyable. NOT keyed by map: a GT3 field races
-- anywhere. A set carries the lock MODE, never the enforcement switch (a load
-- must not start or stop policing). One table for the locals ceiling.
local gset = {
  MAX = 30,
  MAX_NAME = 40,
}

-- Sanitised like layoutFileFor: this reaches a filesystem and a shell.
function gset.fileFor(name)
  local safe = tostring(name or ''):gsub('[^%w%-_%. ]', '_')
  if safe == '' then safe = 'unnamed' end
  return gset.DIR .. '/' .. safe .. '.json'
end

-- Trimmed, capped, filename-safe; '' means nothing usable.
function gset.cleanName(raw)
  local s = tostring(raw or ''):gsub('^%s+', ''):gsub('%s+$', '')
  s = s:gsub('[^%w%-_%. ]', ''):sub(1, gset.MAX_NAME)
  return (s:gsub('%s+$', ''))
end

-- Set names on disk, read from the folder so a hand-dropped set appears.
function gset.names()
  local out = {}
  for _, file in ipairs(listDirectory(gset.DIR)) do
    local base = file:match('^(.*)%.json$')
    if base then out[#out + 1] = base end
  end
  table.sort(out)
  return out
end

function gset.save(name)
  ensureLayoutsDir()
  makeDirectory(gset.DIR)
  local g = M.get()
  local f, ferr = io.open(gset.fileFor(name), 'w')
  if not f then return false, tostring(ferr) end
  -- No `enforce` key (see above).
  f:write(jsonStringify({ version = 1, name = name, mode = g.mode, list = g.list }))
  f:close()
  return true
end

-- The stored set, or nil and a reason. Does not install it: the caller does,
-- through the one path that persists and re-judges.
function gset.read(name)
  local f = io.open(gset.fileFor(name), 'r')
  if not f then return nil, 'no set called "' .. tostring(name) .. '"' end
  local text = f:read('*a')
  f:close()
  local ok, data = pcall(jsonParse, text)
  if not ok or type(data) ~= 'table' or type(data.list) ~= 'table' then
    return nil, 'the file for "' .. tostring(name) .. '" could not be read'
  end
  return data
end

-- The cached compact view. SHARED between broadcasts: nothing may write to it.
function M.snapshot()
  if garageView then return garageView end
  -- M.get() first, so the lazy load has happened.
  local g = M.get()
  local list = {}
  for i, e in ipairs(g.list) do
    -- Neither the signature nor the stored car rides along (the car is kilobytes,
    -- fetched one entry at a time by RM_onTakeGarageCar): a `spawn` flag instead.
    -- `label` is what to show; `default` the captured label of a renamed entry.
    list[i] = { model = e.model, label = garage.nameOf(e), class = e.class,
                default = e.name and e.label or nil,
                spawn = (e.cfg ~= nil or e.pc ~= nil) or nil,
                -- The saved configuration's name, for the lobby's vehicle selector.
                config = type(e.pc) == 'string' and e.pc:match('^/?vehicles/[^/]+/(.+)%.pc$') or nil }
  end
  -- The saved set names, cached here; writing a set drops the cache.
  garageView = { list = list, enforce = g.enforce, mode = g.mode, sets = gset.names() }
  return garageView
end

-- The bare jbeam name: case, a leading path and .jbeam may differ between the
-- list (getJBeamFilename) and the spawn packet ("jbm"). Above garageMatch,
-- which reads it under Model.
local function garageModelKey(model)
  if type(model) ~= 'string' or model == '' then return nil end
  model = model:match('([^/]+)$') or model
  model = model:gsub('%.jbeam$', '')
  model = model:lower()
  if model == '' then return nil end
  return model
end

-- Enforcement only bites when it is switched on AND at least one car has been
-- captured - an empty whitelist would otherwise lock every player out.
local function garageEnforcing()
  local g = M.get()
  return g.enforce and #g.list > 0
end

-- WHICH ENTRY THIS CAR IS under the mode in force, or nil: the ONE place the
-- mode is interpreted, and where the class lives. An entry with no partsSig is
-- skipped in parts mode. Under MODEL the car is matched by the model its
-- signature names (`model=` leads both halves), so any parts and any tune of
-- an approved model pass; with several entries of one model, the first is the
-- one whose class and name it takes.
local function garageMatch(partsSig, fullSig)
  local mode = M.get().mode
  local strict = mode == 'strict'
  local wanted = nil
  if mode == 'model' then
    wanted = garageModelKey(type(partsSig) == 'string' and partsSig:match('^model=([^|]*)') or nil)
    if not wanted then return nil end
  end
  for _, e in ipairs(M.get().list) do
    if wanted then
      if garageModelKey(e.model) == wanted then return e end
    elseif strict then
      if fullSig and fullSig ~= '' and e.sig == fullSig then return e end
    else
      if partsSig and partsSig ~= '' and e.partsSig == partsSig then return e end
    end
  end
  return nil
end

-- Re-rule every driver against the list as it stands (from saveGarageToDisk:
-- capture, removal, clear, enforcement and mode). Reads recorded declarations
-- only; no declaration stays nil, "no answer yet", never an offender.
function M.rejudge()
  local enforcing = garageEnforcing()
  -- The key is the player id M.reject needs.
  for pid, rec in pairs(players) do
    -- One lookup, two answers: the class is re-derived even when not enforcing,
    -- so a newly tagged entry regroups its drivers at once.
    local entry = rec.carSig and garageMatch(rec.carPartsSig, rec.carSig) or nil
    local was, wasCar = rec.class, rec.carLabel
    rec.class = entry and entry.class or nil
    -- A rename reaches the cars already out, not just the next declaration.
    if entry then rec.carLabel = garage.nameOf(entry) end
    if rec.class ~= was or rec.carLabel ~= wasCar then rememberIdentity(rec) end
    local wasOk = rec.carOk
    if not enforcing or not rec.carSig then
      rec.carOk = nil
    else
      rec.carOk = entry ~= nil
    end
    -- And act on it: a driver sitting still never re-declares, so a list swap
    -- that stops covering them must remove their car here. On the TRANSITION only
    -- (no message storm), and NOT mid-session (M.audit names offenders at
    -- the countdown).
    if rec.carOk == false and wasOk ~= false and not sessionUnderWay() then
      M.reject(pid, nil, 'the Garage List changed and no longer covers this car')
    end
  end
end

-- Who is about to start in a car the list does not cover, from recorded
-- verdicts. Admins are listed too (never invisible); carOk nil is "not declared
-- yet", not an offender.
function M.audit()
  local bad = {}
  if not garageEnforcing() then return bad end
  for pid, rec in pairs(players) do
    if rec.carOk == false and isEntrant(rec) then
      bad[#bad + 1] = {
        name  = displayName(rec),
        label = rec.carLabel or '?',
        admin = isAuthenticated(pid) and true or false,
      }
    end
  end
  table.sort(bad, function (a, b) return a.name < b.name end)
  return bad
end

local function garageHasModel(model)
  local wanted = garageModelKey(model)
  if not wanted then return false end
  for _, e in ipairs(M.get().list) do
    if garageModelKey(e.model) == wanted then return true end
  end
  return false
end

-- An approved MODEL with a mismatched signature, captured on a different game
-- build: a game update renamed parts and the admin must re-capture. nil keeps an
-- ordinary rejection's wording.
local function garageVersionSkew(model, clientGame)
  if type(clientGame) ~= 'string' or clientGame == '' then return nil end
  local wanted = garageModelKey(model)
  if not wanted then return nil end
  for _, e in ipairs(M.get().list) do
    if garageModelKey(e.model) == wanted and type(e.game) == 'string'
        and e.game ~= '' and e.game ~= clientGame then
      return e
    end
  end
  return nil
end

-- Tell a driver their car is not allowed and have it deleted. THE DELETION IS
-- THE CLIENT'S: MP.RemoveVehicle wants BeamMP's own vehicle id, and the config
-- report carries veh:getID(), so it matched nothing. The MP.RemoveVehicle call
-- is kept for the spawn hook, which has the right id. `advisory` (tell, do not
-- remove) is passed by nobody now that admins are not exempt; KEPT so the rule
-- can be flipped back from the two call sites.
function M.reject(pid, vid, why, advisory)
  if MP.RemoveVehicle and vid and not advisory then
    pcall(MP.RemoveVehicle, pid, vid)
  end
  MP.TriggerClientEvent(pid, 'RM_VehicleRejected', Util.JsonEncode({
    message = advisory
      and 'Vehicle/Setup not on the Garage List (admin: not removed).'
      or  'Vehicle/Setup not allowed in this session.',
    detail  = why or '',
    -- The client deletes its own car on this flag alone.
    remove  = not advisory,
  }))
  print(string.format('[PhoenixRM] %s vehicle from %s (%s)',
    advisory and 'Flagged' or 'Rejected',
    MP.GetPlayerName(pid) or pid, why or 'not on the Garage List'))
end

-- The model named in BeamMP's spawn or edit packet.
local function garageModelFromPacket(data)
  if type(data) ~= 'string' then return nil end
  return data:match('"jbm"%s*:%s*"([^"]*)"')
end

-- ---------------------------------------------------------------------------
-- Admin events, a driver's car, and BeamMP's own hooks
-- ---------------------------------------------------------------------------
local function installHandlers()
  -- Admin captured the car they are currently driving.
  function RM_onWhitelistVehicle(pid, rawData)
    if not requireAuth(pid) then return end
    if type(rawData) ~= 'string' or rawData == '' then return end
    local ok, data = pcall(Util.JsonDecode, rawData)
    if not ok or type(data) ~= 'table' then
      print('[PhoenixRM] Whitelist rejected: undecodable payload')
      return
    end
    local sig = data.sig and tostring(data.sig) or ''
    if sig == '' or #sig > MAX_SIG_LENGTH then
      -- Answered to the admin, or the car is believed listed when it is not.
      print('[PhoenixRM] Whitelist rejected: missing or oversized configuration signature ('
        .. #sig .. ' bytes, limit ' .. MAX_SIG_LENGTH .. ')')
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false,
        message = sig == ''
          and 'No configuration to capture: the vehicle is still loading, try again'
          or  ('That configuration is too long to store (' .. #sig .. ' bytes, limit '
               .. MAX_SIG_LENGTH .. ')'),
      }))
      return
    end
    local g = M.get()
    local dupe = nil
    for _, e in ipairs(g.list) do
      if e.sig == sig then dupe = e; break end
    end
    if dupe then
      -- A re-capture of a listed car backfills what an older entry lacks: the
      -- stored parts first, else the config path. Nothing else moves (the
      -- signature matched).
      local incoming = (type(data.pc) == 'string' and data.pc ~= '') and data.pc:sub(1, 200) or nil
      local incomingCfg, cfgLen = garageConfigOf(data.cfg)
      if incomingCfg and cfgLen > MAX_CFG_LENGTH then incomingCfg = nil end
      if incomingCfg and dupe.cfg == nil then
        dupe.cfg = incomingCfg
        if incoming then dupe.pc = incoming end
        saveGarageToDisk()
        broadcastState()
        MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
          added = true,
          message = 'Added the stored parts for "' .. garage.nameOf(dupe)
            .. '", so every driver can take this car',
        }))
        print('[PhoenixRM] Garage entry "' .. garage.nameOf(dupe) .. '" gained stored parts ('
          .. cfgLen .. ' bytes, by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
        return
      end
      if incoming and dupe.pc ~= incoming then
        local had = dupe.pc
        dupe.pc = incoming
        saveGarageToDisk()
        broadcastState()
        MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
          added = true,
          -- A path alone only works where the file is: say so.
          message = (had and 'Updated' or 'Added') .. ' the saved config path for "'
            .. garage.nameOf(dupe) .. '". This car still has no stored parts, so only '
            .. 'someone who already has that file can take it.',
        }))
        print('[PhoenixRM] Garage entry "' .. garage.nameOf(dupe) .. '" '
          .. (had and 'repointed to' or 'gained') .. ' config ' .. incoming
          .. ' (by ' .. (MP.GetPlayerName(pid) or pid) .. ')')
        return
      end
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = 'That exact vehicle/setup is already on the Garage List',
      }))
      return
    end
    if #g.list >= MAX_GARAGE_ENTRIES then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = 'Garage List is full (' .. MAX_GARAGE_ENTRIES .. ' entries)',
      }))
      return
    end
    -- An older client sends no partsSig: recovered from the prefix, as on load.
    local partsSig = data.partsSig and tostring(data.partsSig) or ''
    if partsSig == '' or #partsSig > MAX_SIG_LENGTH then
      partsSig = sig:match('^(.*)|vars=')
    end
    local newCfg, newCfgLen = garageConfigOf(data.cfg)
    local entry = {
      model    = tostring(data.model or '?'),
      label    = tostring(data.label or data.model or 'Vehicle'),
      sig      = sig,
      partsSig = partsSig,
      game     = (type(data.game) == 'string' and data.game ~= '') and data.game or nil,
      -- The saved config's path (absent for a car edited in the session).
      pc       = (type(data.pc) == 'string' and data.pc ~= '') and data.pc:sub(1, 200) or nil,
      -- The car: what makes an entry spawnable elsewhere. Over the limit it is
      -- dropped, never truncated.
      cfg      = (newCfgLen <= MAX_CFG_LENGTH) and newCfg or nil,
    }
    if newCfg and newCfgLen > MAX_CFG_LENGTH then
      print('[PhoenixRM] Garage entry "' .. entry.label .. '" came with a '
        .. newCfgLen .. ' byte configuration, over the ' .. MAX_CFG_LENGTH
        .. ' byte limit; stored without it, so only a client that already has the '
        .. 'saved file can take this car')
    end
    g.list[#g.list + 1] = entry
    local wrote, werr = saveGarageToDisk()
    if not wrote then print('[PhoenixRM] Failed to write ' .. GARAGE_FILE .. ': ' .. tostring(werr)) end
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = true, message = 'Added "' .. entry.label .. '" to the Garage List ('
        .. (g.mode == 'strict' and 'Strict: this exact tune'
            or g.mode == 'model' and 'Model: this model, any parts and tune'
            or 'Parts: these parts, any tune') .. ')',
    }))
    local msg = string.format('[PhoenixRM] "%s" added to the Garage List by %s (%d approved)',
      entry.label, MP.GetPlayerName(pid) or pid, #g.list)
    MP.SendChatMessage(-1, msg)
    print(msg)
    broadcastState()
  end

  -- A driver pressed Take: NOT admin-gated (the entry is approved, and the new car
  -- is ruled on like any other). One entry to one player: the stored car is
  -- kilobytes, fetched once on a press.
  function RM_onTakeGarageCar(pid, rawData)
    local idx = decodeNumber(rawData, 'index')
    if not idx then return end
    idx = math.floor(idx)
    local g = M.get()
    local e = g.list[idx]
    if not e then
      -- The list moved under them: answered, never dropped.
      MP.TriggerClientEvent(pid, 'RM_GarageCar', Util.JsonEncode({
        rmProtocol = RM_PROTOCOL,
        message = 'That garage entry is gone: the list changed while you were looking at it',
      }))
      return
    end
    if not e.cfg and not e.pc then
      MP.TriggerClientEvent(pid, 'RM_GarageCar', Util.JsonEncode({
        rmProtocol = RM_PROTOCOL,
        message = 'There is no saved car behind "' .. tostring(garage.nameOf(e))
          .. '": an admin has to re-capture it',
      }))
      return
    end
    MP.TriggerClientEvent(pid, 'RM_GarageCar', Util.JsonEncode({
      rmProtocol = RM_PROTOCOL,
      model = e.model, label = garage.nameOf(e),
      -- Both; the client prefers the parts, the path is the fallback.
      cfg = e.cfg, pc = e.pc,
    }))
  end

  function RM_onClearGarage(pid)
    if not requireAuth(pid) then return end
    local g = M.get()
    local n = #g.list
    g.list = {}
    saveGarageToDisk()
    broadcastState()
    print('[PhoenixRM] Garage List cleared by ' .. (MP.GetPlayerName(pid) or pid)
      .. ' (' .. n .. ' entr' .. (n == 1 and 'y' or 'ies') .. ' removed)')
  end

  -- Drop a single approved car by its position in the list.
  function RM_onRemoveGarageEntry(pid, rawData)
    if not requireAuth(pid) then return end
    local idx = decodeNumber(rawData, 'index')
    if not idx then return end
    idx = math.floor(idx)
    local g = M.get()
    if idx < 1 or idx > #g.list then return end
    local removed = table.remove(g.list, idx)
    saveGarageToDisk()
    broadcastState()
    print('[PhoenixRM] "' .. garage.nameOf(removed) .. '" removed from the Garage List by '
      .. (MP.GetPlayerName(pid) or pid))
  end

  -- Tag an entry with a class (empty clears). NOT idle-locked: it regroups the
  -- board, it does not change the race.
  function RM_onSetGarageClass(pid, rawData)
    if not requireAuth(pid) then return end
    if type(rawData) ~= 'string' or rawData == '' then return end
    local ok, data = pcall(Util.JsonDecode, rawData)
    if not ok or type(data) ~= 'table' then return end
    local idx = math.floor(tonumber(data.index) or 0)
    local g = M.get()
    if idx < 1 or idx > #g.list then return end
    local class = tostring(data.class or '')
    -- Trimmed to the results file's 12-column class field, ASCII only (bytes,
    class = class:gsub('^%s+', ''):gsub('%s+$', ''):sub(1, 12)
    -- not characters, are padded).
    class = class:gsub('[^%w%-%. ]', '')
    g.list[idx].class = (class ~= '') and class or nil
    saveGarageToDisk()
    broadcastState()
    print(string.format('[PhoenixRM] "%s" is now %s (by %s)',
      garage.nameOf(g.list[idx]),
      g.list[idx].class and ('class ' .. g.list[idx].class) or 'unclassified',
      MP.GetPlayerName(pid) or pid))
  end

  -- Give an entry a display name (empty clears). `was` guards against the list
  -- moving: it is addressed by index.
  function RM_onSetGarageName(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local idx = math.floor(tonumber(data.index) or 0)
    local g = M.get()
    local e = g.list[idx]
    if not e then return end
    if type(data.was) == 'string' and data.was ~= garage.nameOf(e) then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = 'The Garage List changed while you were renaming. Try again.' }))
      return
    end
    local name = garage.cleanName(data.name)
    if name == e.label then name = nil end
    e.name = name
    saveGarageToDisk()
    broadcastState()
    print(string.format('[PhoenixRM] Garage entry "%s" is now shown as "%s" (by %s)',
      e.label, garage.nameOf(e), MP.GetPlayerName(pid) or pid))
  end

  -- Save the approved list as a named set.
  function RM_onSaveGarageSet(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local name = gset.cleanName(data.name)
    if name == '' then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = 'That garage set name has nothing usable in it' }))
      return
    end
    local g = M.get()
    if #g.list == 0 then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = 'Nothing to save: the Garage List is empty' }))
      return
    end
    -- Overwriting an existing set is allowed at the cap.
    local existing = false
    for _, n in ipairs(gset.names()) do if n == name then existing = true break end end
    if not existing and #gset.names() >= gset.MAX then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = 'Too many saved garage sets (' .. gset.MAX .. '); delete one first' }))
      return
    end
    local ok, err = gset.save(name)
    if not ok then
      print('[PhoenixRM] Could not write garage set "' .. name .. '": ' .. tostring(err))
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = 'Could not write that garage set to disk' }))
      return
    end
    garage.changed()       -- the set list changed, and it rides the push
    local msg = string.format('[PhoenixRM] Garage set "%s" %s by %s (%d car(s), %s)',
      name, existing and 'updated' or 'saved', MP.GetPlayerName(pid) or pid, #g.list, g.mode)
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = true, message = 'Saved "' .. name .. '" (' .. #g.list .. ' car(s), '
        .. garage.modeLabel(g.mode) .. ')' }))
    MP.SendChatMessage(-1, msg)
    print(msg)
  end

  -- Install a saved set, REPLACING the list or ADDING to it (how a multi-class
  -- night is built from per-class sets). Idle-locked: a swap mid-race changes who
  -- is legal under running cars. One handler: only the last step differs.
  function RM_onLoadGarageSet(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local name = gset.cleanName(data.name)
    if name == '' then return end
    local append = data.append == true
    if sessionUnderWay() then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false,
        message = 'Finish the session before ' .. (append and 'adding another'
          or 'loading a different') .. ' garage set' }))
      return
    end
    local stored, why = gset.read(name)
    if not stored then
      MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
        added = false, message = tostring(why) }))
      return
    end
    local g = M.get()
    -- Adding to an empty list is a load (the mode comes off the set).
    if append and #g.list == 0 then append = false end
    -- Rebuilt as loadGarageFromDisk does, so an old or hand-edited set cannot put
    -- a half-formed entry on the live list.
    local list = {}
    for _, e in ipairs(stored.list) do
      if type(e) == 'table' and type(e.sig) == 'string' and e.sig ~= '' then
        local partsSig = e.partsSig
        if type(partsSig) ~= 'string' or partsSig == '' then
          partsSig = e.sig:match('^(.*)|vars=')
        end
        list[#list + 1] = {
          model    = tostring(e.model or '?'),
          label    = tostring(e.label or e.model or 'Vehicle'),
          name     = garage.cleanName(e.name),
          class    = (type(e.class) == 'string' and e.class ~= '') and e.class or nil,
          sig      = e.sig,
          partsSig = partsSig,
          game     = (type(e.game) == 'string' and e.game ~= '') and e.game or nil,
          pc       = (type(e.pc) == 'string' and e.pc ~= '') and e.pc or nil,
          -- The stored car travels with the set, or it comes back unspawnable.
          cfg      = (garageConfigOf(e.cfg)),
        }
      end
    end
    -- The mode travels with the series; the enforcement switch never does.
    local mode = garage.validMode(stored.mode) or 'parts'

    local added, skipped = #list, 0
    if append then
      -- The modes must agree: merging Parts and Strict would silently re-rule one
      -- side's cars.
      if mode ~= g.mode then
        MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
          added = false,
          message = '"' .. name .. '" is a ' .. garage.modeLabel(mode)
            .. ' set and the list is ' .. garage.modeLabel(g.mode)
            .. '. The two rule cars differently, so they cannot be merged: load it '
            .. 'on its own, or re-save one of them in the other mode.' }))
        return
      end
      -- Deduped on the FULL signature only: two tunes of the same parts are two
      -- entries a driver can spawn.
      local have = {}
      for _, e in ipairs(g.list) do have[e.sig] = true end
      local fresh = {}
      for _, e in ipairs(list) do
        if have[e.sig] then
          skipped = skipped + 1
        else
          have[e.sig] = true
          fresh[#fresh + 1] = e
        end
      end
      -- Refused whole, never part-loaded (the missing cars would be found by a
      -- driver being deleted).
      if #g.list + #fresh > MAX_GARAGE_ENTRIES then
        MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
          added = false,
          message = 'Adding "' .. name .. '" would need ' .. (#g.list + #fresh)
            .. ' entries and the Garage List holds ' .. MAX_GARAGE_ENTRIES
            .. '. Nothing was added.' }))
        return
      end
      for _, e in ipairs(fresh) do g.list[#g.list + 1] = e end
      added = #fresh
    else
      g.list = list
      g.mode = mode
    end
    -- Persists and re-judges every driver.
    saveGarageToDisk()
    broadcastState()
    local dupNote = skipped > 0
      and (', ' .. skipped .. ' already on the list') or ''
    local msg = string.format('[PhoenixRM] Garage set "%s" %s by %s (%d car(s)%s, %d total, %s%s)',
      name, append and 'added' or 'loaded', MP.GetPlayerName(pid) or pid, added, dupNote,
      #g.list, garage.modeLabel(g.mode),
      g.enforce and ', enforcing' or ', not enforced')
    MP.TriggerClientEvent(pid, 'RM_GarageResult', Util.JsonEncode({
      added = true,
      message = (append
        and ('Added "' .. name .. '": ' .. added .. ' car(s)' .. dupNote
             .. ', ' .. #g.list .. ' on the list')
        or ('Loaded "' .. name .. '": ' .. added .. ' car(s)'))
        .. ', ' .. garage.modeLabel(g.mode)
        .. (g.enforce and '' or ' (enforcement is still off)') }))
    MP.SendChatMessage(-1, msg)
    print(msg)
  end

  -- Delete a garage set: ADMIN ONLY (nothing puts it back). Clear Garage is not,
  -- because any saved set refills the live list.
  function RM_onDeleteGarageSet(pid, rawData)
    if not auth.requireFull(pid) then return end
    local data = adminPayload(pid, rawData)
    if not data then return end
    local name = gset.cleanName(data.name)
    if name == '' then return end
    removeFile(gset.fileFor(name))
    garage.changed()
    print('[PhoenixRM] Garage set "' .. name .. '" deleted by '
      .. (MP.GetPlayerName(pid) or pid))
  end

  function RM_onSetGarageEnforce(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    M.get().enforce = data.enabled == true or data.enabled == 1
    saveGarageToDisk()
    broadcastState()
    print('[PhoenixRM] Garage enforcement '
      .. (garage.enforce and ('ENABLED (' .. garage.mode .. ')') or 'disabled')
      .. ' by ' .. (MP.GetPlayerName(pid) or pid))
  end

  -- Model, Parts or Strict; saveGarageToDisk re-judges every driver.
  function RM_onSetGarageMode(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local mode = garage.validMode(tostring(data.mode or ''))
    if not mode then return end
    local g = M.get()
    if g.mode == mode then return end
    g.mode = mode
    saveGarageToDisk()
    broadcastState()
    print('[PhoenixRM] Garage mode set to ' .. mode .. ' by ' .. (MP.GetPlayerName(pid) or pid))
  end

  -- A client declared its car's configuration. Recorded whether or not enforcing,
  -- so switching it on can audit at once. Admins are refused like everyone (see
  -- M.reject to restore the exemption).
  function RM_onVehicleConfig(pid, rawData)
    if type(rawData) ~= 'string' or rawData == '' then return end
    local ok, data = pcall(Util.JsonDecode, rawData)
    if not ok or type(data) ~= 'table' then return end
    local sig = data.sig and tostring(data.sig) or ''
    if #sig > MAX_SIG_LENGTH then return end
    local partsSig = data.partsSig and tostring(data.partsSig) or ''
    -- An older client sends one signature: its parts half is the prefix.
    if partsSig == '' and sig ~= '' then partsSig = sig:match('^(.*)|vars=') or '' end
    local model = data.model and tostring(data.model) or ''

    -- A signature with no parts ('model=X|parts=', reported a frame too early) is
    -- never ruled on, and the standing verdict is left alone.
    if partsSig == '' or partsSig:match('|parts=$') then return end

    local rec = ensurePlayer(pid)
    local entry = garageMatch(partsSig, sig)
    if rec then
      rec.carSig      = sig
      rec.carPartsSig = partsSig
      -- The list's name for it, so lap records match the Garage tab.
      rec.carLabel    = entry and garage.nameOf(entry)
        or (data.label and tostring(data.label) or model)
      rec.carGame     = data.game and tostring(data.game) or nil
      -- The class does not wait for enforcement: scoring classes without policing
      -- setups is a fair thing to want.
      rec.class = entry and entry.class or nil
      rememberIdentity(rec)
    end

    if not garageEnforcing() then
      -- Not enforcing: clear the verdict rather than leave a stale red mark.
      if rec then rec.carOk = nil end
      return
    end

    local allowed = entry ~= nil
    if rec then rec.carOk = allowed end
    if allowed then return end

    -- Both signatures side by side in the console, for the admin (truncated).
    local gmode = M.get().mode
    local shown = gmode == 'strict' and sig or gmode == 'model' and model or partsSig
    print(string.format('[PhoenixRM] Garage mismatch (%s mode) for %s',
      M.get().mode, MP.GetPlayerName(pid) or pid))
    print('[PhoenixRM]   driving: ' .. shown:sub(1, 300))
    for _, e in ipairs(M.get().list) do
      if garageModelKey(e.model) == garageModelKey(model) then
        local listed = gmode == 'strict' and e.sig or gmode == 'model' and e.model or e.partsSig
        print('[PhoenixRM]   listed : ' .. tostring(listed):sub(1, 300))
      end
    end

    local stale = garageVersionSkew(model, data.game and tostring(data.game) or nil)
    if stale then
      M.reject(pid, nil, 'the Garage List entry for "' .. garage.nameOf(stale)
        .. '" was captured on BeamNG ' .. stale.game .. ' and you are on '
        .. tostring(data.game) .. ': a game update can rename vehicle parts, so an '
        .. 'admin needs to re-capture the Garage List')
      return
    end
    -- Naming the mode tells the driver whether to undo a part swap or a tune.
    M.reject(pid, nil, gmode == 'strict'
      and 'this exact setup is not on the Garage List (Strict: parts AND tuning are locked)'
      or  gmode == 'model'
      and ('this model is not on the Garage List (Model: any parts and tune of an '
          .. 'approved model are allowed)')
      or  'these parts are not on the Garage List (Parts: tuning and paint are free, '
          .. 'parts are locked)')
  end

  -- BeamMP spawn/edit hooks: a model not on the list is cancelled at once
  -- (return 1); the setup is ruled on by RM_VehicleConfig.
  function RM_onVehicleSpawn(pid, vid, data)
    local model = garageModelFromPacket(data)
    if garageEnforcing() and model and not garageHasModel(model) then
      M.reject(pid, vid, 'vehicle "' .. model .. '" is not on the Garage List')
      return 1  -- cancel the spawn
    end
    -- Allowed: they have a car now. Not asked of BeamMP, whose list does not hold
    -- it while this runs. NEVER AN ENTRY: a driver the grid formed without
    -- presses Join (the panel offers it off the broadcast), or an admin places
    -- them. Guarded: nothing here may cost anyone their spawn.
    if model == 'unicycle' then return end
    local ok, err = pcall(function ()
      local rec = players[pidKey(pid)]
      if rec and rec.noCar then
        rec.noCar = nil
        broadcastState()
      end
    end)
    if not ok then print('[PhoenixRM] Car spawn bookkeeping failed: ' .. tostring(err)) end
  end

  -- A car gone: still one left? The deleted one may still be on BeamMP's list.
  -- A slot already handed out is kept: deleting and respawning on the grid is
  -- not leaving it.
  function RM_onVehicleDeleted(pid, vid)
    local rec = players[pidKey(pid)]
    if not rec then return end
    local noCar = (not race.hasCar(rec.id, vid)) or nil
    if noCar == rec.noCar then return end
    rec.noCar = noCar
    broadcastState()
  end

  function RM_onVehicleEdited(pid, vid, data)
    if not garageEnforcing() then return end
    local model = garageModelFromPacket(data)
    if model and not garageHasModel(model) then
      M.reject(pid, vid, 'edited into "' .. model .. '", which is not on the Garage List')
      return 1  -- cancel the edit
    end
  end
end

function M.init(h)
  race, players, auth, RM_PROTOCOL = h.race, h.players, h.auth, h.RM_PROTOCOL
  adminPayload, broadcastState, decodeNumber = h.adminPayload, h.broadcastState, h.decodeNumber
  displayName, ensureLayoutsDir = h.displayName, h.ensureLayoutsDir
  ensurePlayer, isAuthenticated, isEntrant = h.ensurePlayer, h.isAuthenticated, h.isEntrant
  jsonParse, jsonStringify, listDirectory = h.jsonParse, h.jsonStringify, h.listDirectory
  makeDirectory, pidKey, rememberIdentity = h.makeDirectory, h.pidKey, h.rememberIdentity
  removeFile, requireAuth, sessionUnderWay = h.removeFile, h.requireAuth, h.sessionUnderWay
  GARAGE_FILE, gset.DIR = h.DATA_DIR .. '/garage.json', h.DATA_DIR .. '/Garage'
  -- A reload of main.lua keeps this file loaded: start from the disk again.
  garage.enforce, garage.mode, garage.list = false, 'parts', {}
  garage.seq, garage.boot = 0, os.time()
  garageLoaded, garageView = false, nil
  installHandlers()
end

return M
