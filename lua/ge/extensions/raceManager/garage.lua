-- PhoenixRM: THE GARAGE LIST, the client half.
--
-- The server sees only the jbeam model, so the exact build is fingerprinted here
-- (model, parts, tuning) and declared whenever it changes. The list, the modes
-- and every ruling are the server's (server/RaceManager/garage.lua). This also
-- takes a car off the list, and deletes our own when the server refuses it.

local D = {}

-- What the panel calls, by name: raceManager.lua copies it onto the extension.
local M = {}
D.panel = M

-- Assigned by init.
local fromCurrentServer, inMultiplayer, ownVehicle, playerVehicle, vehicleId
local pushNotice, editorMsg, onGarage

-- The setup's name. Since v0.39 the .pc filename is only a sanitised derivative
-- of it, so the config's own name keys come first; the stem is the fallback.
local function configDisplayName(cfg)
  if type(cfg) ~= 'table' then return nil end
  for _, key in ipairs({ 'configName', 'name', 'title' }) do
    local v = cfg[key]
    if type(v) == 'string' and v ~= '' then return v end
  end
  if type(cfg.partConfigFilename) == 'string' then
    return cfg.partConfigFilename:match('([^/\\]+)%.pc$')
  end
  return nil
end

-- The BeamNG build, reported so the server can explain a Garage List that stops
-- matching after a game update renames parts (v0.39 did). nil = unknown, never
-- a mismatch.
local function gameVersion()
  for _, name in ipairs({ 'beamng_versionb', 'beamng_version', 'beamng_buildinfo' }) do
    local ok, v = pcall(function () return _G[name] end)
    if ok and type(v) == 'string' and v ~= '' then return v end
  end
  return nil
end

-- THE STATE, fresh at every init (a module outlives a reload of the extension):
--   pcCache       the spawn configuration, digested once per car (an edited
--                 car's partConfig is the whole build inline, ~73 KB: hashing
--                 it every poll hitched the game every two seconds)
--   vehParts      the digests the car itself reported
--   vehProbe      what the car last said about itself, for the panel
--   probeLeft     cooldown between questions to the vehicle
--   probesLeft    hard cap, so a silent car is not asked forever
--   settleSig     the signature we have been seeing
--   settleCount   how many polls running it has been the same
--   SETTLE_POLLS  how many it takes to be believed
--   lastDeclared  the previous declaration, for the log only
local function freshState()
  return {
    pcCache = nil, vehParts = nil, vehProbe = nil,
    probeLeft = 0, probesLeft = 3,
    settleSig = nil, settleCount = 0, SETTLE_POLLS = 3,
    lastDeclared = nil,
    -- The last signature this client captured, so a rejection can say whether
    -- the car's identity moved since it was approved.
    lastCaptured = nil,
    -- Parts from BeamMP's spawn event, by vehicle id (see watchMPSpawns).
    spawnParts = {},
    spawnHooked = false,
    -- Vehicles BeamMP announced an edit for: their spawn parts are fresh.
    editPc = {},
    -- Vehicles whose spawn parts were dropped as stale. They must not fall back
    -- to the spawn config, which keys differently (see readSpawnConfig).
    mpDropped = {},
    -- The UI router timed out entering "play" (see D.unstickUi).
    uiPlayStuck = false,
  }
end

local garage

-- Livery slots (paint, plates, decals) are not part of the build: changing one
-- must never read as a part change. Matched on the slot name, narrowly:
-- `skidplate` is a real part, so plates are matched as `licenseplate` in full.
local function isCosmeticSlot(name)
  name = tostring(name):lower()
  return name:find('paint', 1, true) ~= nil
      or name:find('licenseplate', 1, true) ~= nil
      or name:find('license_plate', 1, true) ~= nil
      or name:find('livery', 1, true) ~= nil
      or name:find('decal', 1, true) ~= nil
      or name:find('skin', 1, true) ~= nil
end

-- THE DIGEST: `count:length:hashA:hashB` over the sorted "key=value;" form,
-- computed IDENTICALLY here and in the vehicle VM so a car's identity does not
-- depend on which source answered. `skipCosmetic` for the parts half only.
local function digestOf(t, skipCosmetic)
  if type(t) ~= 'table' then return '0:0:0:0' end
  local keys, n = {}, 0
  for k in pairs(t) do
    if not (skipCosmetic and isCosmeticSlot(k)) then
      keys[#keys + 1] = tostring(k); n = n + 1
    end
  end
  table.sort(keys)
  local out = {}
  for i = 1, #keys do
    local v = t[keys[i]]
    -- QUANTIZED to three decimals: %.6g wrote float noise in the last digits,
    -- so one untouched car hashed differently across spawns.
    if type(v) == 'number' then v = string.format('%.3f', v) else v = tostring(v) end
    out[#out + 1] = keys[i] .. '=' .. v
  end
  local str = table.concat(out, ';')
  local h1, h2 = 5381, 0
  for i = 1, #str do
    local c = str:byte(i)
    h1 = (h1 * 33 + c) % 4294967296
    h2 = (h2 * 65599 + c) % 4294967296
  end
  return n .. ':' .. #str .. ':' .. h1 .. ':' .. h2
end

-- The same digest for a plain string. An edited car's partConfig is the whole
-- configuration inline, past the server's 4000-byte signature limit.
local function digestText(str)
  if type(str) ~= 'string' or str == '' then return '-' end
  local h1, h2 = 5381, 0
  for i = 1, #str do
    local c = str:byte(i)
    h1 = (h1 * 33 + c) % 4294967296
    h2 = (h2 * 65599 + c) % 4294967296
  end
  return #str .. ':' .. h1 .. ':' .. h2
end

-- THE PARTS, DUG OUT OF THE SPAWN CONFIG, for an edited car whose partConfig
-- is the whole configuration. Three traps:
--   * It is a Lua table literal, not JSON: jsonDecode only when it looks like it.
--   * Load it with loadstring: LuaJIT's `load` rejects a string (the 5.3 test
--     harness accepts one, so tests cannot catch this).
--   * There is no flat `parts`: walk partsTree.children, keyed by SLOT NAME
--     (as BeamMP's spawn record and BeamJoy's convertPartsTree are), or one car
--     digests two ways depending on the source.
local function collectPartsTree(node, path, out, depth)
  if type(node) ~= 'table' or depth > 24 then return end
  local kids = node.children
  if type(kids) ~= 'table' then return end
  for slot, child in pairs(kids) do
    if type(child) == 'table' then
      local chosen = child.chosenPartName
      -- An empty slot is recorded ('-'): "no roof rack" differs from a rack.
      out[tostring(slot)] = (type(chosen) == 'string' and chosen ~= '') and chosen or '-'
      collectPartsTree(child, path, out, depth + 1)
    end
  end
end

-- The parts live in config.partsTree; config.parts is empty. nil when there is
-- no tree, so callers keep their "not loaded yet" handling.
function D.partsFromTree(cfg)
  if type(cfg) ~= 'table' or type(cfg.partsTree) ~= 'table' then return nil end
  local out = {}
  collectPartsTree(cfg.partsTree, '', out, 0)
  if next(out) == nil then return nil end
  return out
end

-- THE PAINT, read off the vehicle: a .pc's `paints` is only written when an
-- admin ticks "save paints", so an entry built from parts alone came back in the
-- model's default colour. Never part of any signature.
function D.paintsFrom(veh)
  if not veh or type(createVehiclePaint) ~= 'function' then return nil end
  local out = {}
  -- The three layers, read off the fields spawn.setVehicleObject writes them to
  -- (color, colorPalette0, colorPalette1), so they round trip. getColorFTable
  -- returned nothing here. `paintField`, not `field`: that shadows a top-level
  -- local (tests/scope_test.lua).
  for i, paintField in ipairs({ 'color', 'colorPalette0', 'colorPalette1' }) do
    local got = nil
    pcall(function ()
      local c = veh[paintField]
      -- createVehiclePaint substitutes WHITE for a missing .x; skip instead.
      if type(c.x) ~= 'number' then return end
      local md = nil
      pcall(function ()
        if type(stringToTable) == 'function' then
          md = stringToTable(veh:getField('metallicPaintData', i - 1))
        end
      end)
      if type(md) ~= 'table' then md = nil end
      local paint = createVehiclePaint(c, md)
      if type(validateVehiclePaint) == 'function' then pcall(validateVehiclePaint, paint) end
      got = paint
    end)
    -- Stop at the first missing layer: the list is positional.
    if not got then break end
    out[#out + 1] = got
  end
  return (#out > 0) and out or nil
end

-- The car as BeamNG will spawn it: the parts themselves, not a .pc path only
-- the capturing admin has (a missing file spawns the model's default, which
-- then failed enforcement). '-' (empty slot in a signature) becomes '' for the
-- loader.
function D.spawnConfigFrom(cfg)
  local parts = D.partsFromTree(cfg)
  if not parts and type(cfg) == 'table' and type(cfg.parts) == 'table'
     and next(cfg.parts) ~= nil then
    parts = cfg.parts
  end
  if not parts then return nil end
  local out = {}
  for slot, part in pairs(parts) do
    out[slot] = (part == '-') and '' or part
  end
  return { parts = out,
           vars = (type(cfg) == 'table' and type(cfg.vars) == 'table') and cfg.vars or {} }
end

-- CATCH THE PARTS AS THEY GO PAST. A car spawned from a saved config exposes
-- nothing afterwards (partConfig is a path; partmgmt, vehData and the car report
-- 0), but BeamMP's spawn and edit events carry a flat `parts` table. Wrap them
-- and keep it. The original is always called; the payload shape is not assumed.
local function watchMPSpawns()
  if garage.spawnHooked then return end
  if not (MPVehicleGE and type(MPVehicleGE.onServerVehicleSpawned) == 'function') then
    return
  end

  -- Shared by both wrappers; `what` is 'spawn' or 'edit'.
  local function catch(args, argc, what)
    pcall(function ()
      for i = 1, argc do
        local a = args[i]
        if type(a) == 'string' and a:sub(1, 1) == '{' and type(jsonDecode) == 'function' then
          local okD, decoded = pcall(jsonDecode, a)
          if okD and type(decoded) == 'table' then a = decoded end
        end
        if type(a) == 'table' then
          local cfg = type(a.vcf) == 'table' and a.vcf or a
          if type(cfg.parts) == 'table' and next(cfg.parts) ~= nil then
            local id = a.vid or a.gameVehicleID or cfg.vid
            if id ~= nil then
              local n = 0
              for _ in pairs(cfg.parts) do n = n + 1 end
              local pc = cfg.partConfigFilename
              if what == 'spawn' then
                garage.spawnParts[tostring(id)] = cfg.parts
              else
                -- An edit refills the parts: the spawn event fires once.
                garage.spawnParts[tostring(id)] = cfg.parts
                -- Always truthy: an edit payload need not name a config.
                garage.editPc[tostring(id)] = pc or '(unnamed)'
              end
              garage.mpDropped[tostring(id)] = nil
              log('I', 'raceManager', 'Caught ' .. n .. ' parts from the BeamMP '
                .. what .. ' event for vehicle ' .. tostring(id)
                .. ' (' .. tostring(pc or '?') .. ')')
            end
          end
        end
      end
    end)
  end

  local original = MPVehicleGE.onServerVehicleSpawned
  MPVehicleGE.onServerVehicleSpawned = function (...)
    -- `...` does not reach inside the pcall's function.
    local args, argc = { ... }, select('#', ...)
    catch(args, argc, 'spawn')
    return original(...)
  end

  -- Edits refresh the caught parts; logged when absent, since silence reads as
  -- "no edit happened".
  if type(MPVehicleGE.onServerVehicleEdited) == 'function' then
    local originalEdit = MPVehicleGE.onServerVehicleEdited
    MPVehicleGE.onServerVehicleEdited = function (...)
      local args, argc = { ... }, select('#', ...)
      catch(args, argc, 'edit')
      return originalEdit(...)
    end
  else
    log('W', 'raceManager', 'MPVehicleGE.onServerVehicleEdited is ABSENT on '
      .. 'this build, so no edit can ever be announced')
  end

  garage.spawnHooked = true
  log('I', 'raceManager', 'Watching BeamMP spawn events for vehicle parts')
end

local function partsFromMP(vid)
  -- The spawn event first: the only source for a car spawned from a saved config.
  local caught = garage.spawnParts[tostring(vid)]
  if type(caught) == 'table' and next(caught) ~= nil then
    return caught, 'spawn event'
  end

  if not (MPVehicleGE and type(MPVehicleGE.getVehicles) == 'function') then
    return nil, 'no MPVehicleGE'
  end
  local list = nil
  pcall(function () list = MPVehicleGE.getVehicles() end)
  if type(list) ~= 'table' then return nil, 'no vehicle list' end
  for _, v in pairs(list) do
    if type(v) == 'table' and tostring(v.gameVehicleID) == tostring(vid) then
      for _, key in ipairs({ 'vcf', 'vehicleConfig', 'config', 'spawnData', 'data' }) do
        local c = v[key]
        if type(c) == 'table' then
          if type(c.parts) == 'table' and next(c.parts) ~= nil then
            return c.parts, key
          end
          if type(c.vcf) == 'table' and type(c.vcf.parts) == 'table'
              and next(c.vcf.parts) ~= nil then
            return c.vcf.parts, key .. '.vcf'
          end
        end
      end
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      return nil, 'no parts on the MP record; it has: ' .. table.concat(keys, ' ')
    end
  end
  return nil, 'vehicle ' .. tostring(vid) .. ' is not in the MP list'
end

local function partsFromConfigString(str)
  if type(str) ~= 'string' or #str < 2 then return nil end
  if str:match('%.pc$') then return nil end

  local cfg = nil
  -- jsonDecode only when it looks like JSON; BeamNG writes Lua ({["key"]=...}).
  if str:sub(1, 2) == '{"' and type(jsonDecode) == 'function' then
    pcall(function () cfg = jsonDecode(str) end)
  end
  if type(cfg) ~= 'table' and type(deserialize) == 'function' then
    cfg = nil
    pcall(function () cfg = deserialize(str) end)
  end
  if type(cfg) ~= 'table' then
    cfg = nil
    -- loadstring first: on LuaJIT it is the only one that takes source.
    local mk = loadstring or load
    pcall(function ()
      local fn = mk('return ' .. str, 'partConfig')
      if fn then
        -- No environment: it only needs to build a table.
        if setfenv then setfenv(fn, {}) end
        cfg = fn()
      end
    end)
  end
  if type(cfg) ~= 'table' then return nil end

  -- The tree is the real shape; a flat `parts` is accepted too.
  if type(cfg.partsTree) == 'table' then
    local out = {}
    collectPartsTree(cfg.partsTree, '', out, 0)
    if next(out) ~= nil then return out end
  end
  if type(cfg.parts) ~= 'table' and type(cfg.config) == 'table' then
    cfg = cfg.config
  end
  if type(cfg.parts) ~= 'table' or next(cfg.parts) == nil then return nil end
  return cfg.parts
end

-- Ask the car for its DIGEST, never its configuration (compiling a whole config
-- as Lua every poll froze the game once a part changed). No bitwise operators:
-- the vehicle VM's Lua is not ours to choose. `userAsked` (Whitelist pressed)
-- bypasses the poll's budget, which is usually spent by then.
local function requestVehicleParts(veh, userAsked)
  if not veh then return end
  if userAsked then
    if garage.probeLeft > 13.0 then return end        -- asked less than 2s ago
  elseif garage.probeLeft > 0 or garage.probesLeft <= 0 then
    return
  end
  -- Fifteen seconds: this runs in the vehicle VM on the PHYSICS THREAD. A part
  -- change respawns the car and re-arms this; the timer only catches a re-tune.
  garage.probeLeft = 15.0
  if not userAsked then garage.probesLeft = garage.probesLeft - 1 end
  if not garage.vehProbe then garage.vehProbe = 'asked' end
  pcall(function ()
    veh:queueLuaCommand([==[
      pcall(function ()
        -- `rmDigest`, not `D`: tests/scope_test.lua scans this string too.
        -- Hashed incrementally, so no config-sized string is built on the
        -- physics thread; the result equals digestOf() byte for byte.
        -- rmCosmetic must match isCosmeticSlot exactly, or a car digests two
        -- ways and stops matching its own whitelist entry.
        local function rmCosmetic(name)
          name = tostring(name):lower()
          return name:find('paint', 1, true) ~= nil
              or name:find('licenseplate', 1, true) ~= nil
              or name:find('license_plate', 1, true) ~= nil
              or name:find('livery', 1, true) ~= nil
              or name:find('decal', 1, true) ~= nil
              or name:find('skin', 1, true) ~= nil
        end
        local function rmDigest(t, skipCosmetic)
          if type(t) ~= 'table' then return '0:0:0:0' end
          local k, n = {}, 0
          for a in pairs(t) do
            if not (skipCosmetic and rmCosmetic(a)) then
              k[#k+1] = tostring(a); n = n + 1
            end
          end
          table.sort(k)
          local h1, h2, len = 5381, 0, 0
          local function feed(str)
            for i = 1, #str do
              local c = str:byte(i)
              h1 = (h1 * 33 + c) % 4294967296
              h2 = (h2 * 65599 + c) % 4294967296
            end
            len = len + #str
          end
          for i = 1, #k do
            if i > 1 then feed(';') end
            local val = t[k[i]]
            -- Quantized as digestOf does (three decimals, fixed width).
            if type(val) == 'number' then val = string.format('%.3f', val)
            else val = tostring(val) end
            feed(k[i]); feed('='); feed(val)
          end
          return n .. ':' .. len .. ':' .. h1 .. ':' .. h2
        end
        -- `v.config` first: partmgmt.getConfig() assembles the config, real
        -- work on the physics thread every poll.
        local cfg
        if type(v) == 'table' and type(v.config) == 'table'
            and type(v.config.parts) == 'table' and next(v.config.parts) ~= nil then
          cfg = v.config
        elseif partmgmt and partmgmt.getConfig then
          local c = partmgmt.getConfig()
          if type(c) == 'table' then cfg = c end
        end
        cfg = cfg or (type(v) == 'table' and v.config) or {}
        obj:queueGameEngineLua('raceManager.onVehicleDigest("'
          .. rmDigest(cfg.parts, true) .. '","' .. rmDigest(cfg.vars) .. '")')
      end)
    ]==])
  end)
end

local function localVehicleConfig(userAsked)
  local veh = ownVehicle()
  if not veh then return nil, 'Get in a vehicle first' end
  local attached = playerVehicle()
  if attached and vehicleId(attached) ~= vehicleId(veh) then
    return nil, 'Switch back to your own car first'
  end
  local model = '?'
  pcall(function () model = tostring(veh:getJBeamFilename()) end)
  local vid = vehicleId(veh)

  -- configPc is the saved config's PATH (opts.config for replaceVehicle), nil
  -- for a car edited in the session.
  local parts, vars, configName, source, configPc = {}, {}, nil, nil, nil
  -- The car in the shape another client can spawn it from (spawnConfigFrom).
  local spawnCfg = nil
  local offered, notes = 0, {}

  -- First non-empty answer wins. No vehicle has zero parts, so empty means the
  -- source could not see this car.
  local function take(cfg, from)
    if next(parts) ~= nil or type(cfg) ~= 'table' then return end
    -- partsTree first; `parts` is empty on a live client.
    local got = D.partsFromTree(cfg)
    if not got and type(cfg.parts) == 'table' and next(cfg.parts) ~= nil then
      got = cfg.parts
    end
    if not got then return end
    parts      = got
    vars       = type(cfg.vars) == 'table' and cfg.vars or {}
    -- From the same table as the signature parts, so the entry spawns this car.
    spawnCfg   = D.spawnConfigFrom(cfg)
    -- The colour, read off the vehicle (D.paintsFrom).
    if spawnCfg then spawnCfg.paints = D.paintsFrom(veh) end
    configName = configDisplayName(cfg)
    if type(cfg.partConfigFilename) == 'string' and cfg.partConfigFilename ~= '' then
      configPc = cfg.partConfigFilename
    end
    source     = from
  end

  -- What each source answered, for the refusal shown in the panel: 'absent' is
  -- no API; a number is an API that found that many parts (0: not this car).
  local function note(from, ok, cfg)
    if not ok then notes[#notes + 1] = from .. '=error'; return end
    if type(cfg) ~= 'table' then
      notes[#notes + 1] = from .. '=' .. type(cfg)
      return
    end
    -- Counted the same way `take` resolves, or the panel misreports.
    local n, seen = 0, D.partsFromTree(cfg)
    if not seen and type(cfg.parts) == 'table' then seen = cfg.parts end
    if type(seen) == 'table' then for _ in pairs(seen) do n = n + 1 end end
    notes[#notes + 1] = from .. '=' .. n
  end

  -- THE PER-VEHICLE STORE FIRST, pinned to this vehicle id. partmgmt answers
  -- about whichever car is current and gave one untouched car two alternating
  -- digests, so a whitelisted car was refused on the other answer.
  if core_vehicle_manager and core_vehicle_manager.getVehicleData and vid then
    offered = offered + 1
    local ok, data = pcall(core_vehicle_manager.getVehicleData, vid)
    if ok and type(data) == 'table' then take(data.config, 'vehicleData') end
    note('vehData', ok, type(data) == 'table' and data.config or data)
  else
    notes[#notes + 1] = 'vehData=absent'
  end

  -- Fallback: on a build with an empty per-vehicle store it is the only source.
  -- Named in the log, so a wandering signature can be recognised.
  if core_vehicle_partmgmt and core_vehicle_partmgmt.getConfig then
    offered = offered + 1
    local ok, cfg = pcall(core_vehicle_partmgmt.getConfig)
    if ok then take(cfg, 'partmgmt') end
    note('partmgmt', ok, cfg)
  else
    notes[#notes + 1] = 'partmgmt=absent'
  end

  -- EACH SOURCE FOR WHAT IT IS GOOD AT: tuning always from the car (it reports
  -- a re-tune live, and no parts), parts always from the config. Preferring
  -- either "when available" changes a signature's shape under a stored entry.
  local pd, vd = nil, nil
  if garage.vehParts and garage.vehParts.vid == vid and garage.vehParts.pd then
    pd, vd = garage.vehParts.pd, garage.vehParts.vd
    notes[#notes + 1] = 'car=' .. (pd:match('^(%d+)') or '?')
  else
    notes[#notes + 1] = 'car=' .. (garage.vehProbe or 'none')
  end

  -- The car never supplies the parts: '0:0:0:0' is cleared here so a real parts
  -- list below can fill it.
  if pd == '0:0:0:0' then pd = nil end

  -- A parts table read here is digested exactly as the car does it, so both
  -- routes produce one signature shape.
  if not pd and next(parts) ~= nil then
    pd, vd = digestOf(parts, true), digestOf(vars)
  end

  -- The spawn config, read and digested ONCE per car: it can be tens of KB.
  local function readSpawnConfig()
    local raw = nil
    pcall(function () raw = veh:getField('partConfig', 0) end)

    -- THE PARTS CAUGHT AT SPAWN CAN BE OLDER THAN THE CAR: with no edit event,
    -- an inline partConfig proves a rebuild, so the caught parts are dropped.
    local key = tostring(vid)
    if type(raw) == 'string' and raw ~= '' and not raw:match('%.pc$')
        and garage.spawnParts[key] and not garage.editPc[key] then
      garage.spawnParts[key] = nil
      garage.mpDropped[key] = true
      log('W', 'raceManager', 'The parts caught at spawn are older than this '
        .. 'car (its configuration is now inline, ' .. #raw .. ' bytes) and '
        .. 'BeamMP announced no edit, so they are dropped rather than left to '
        .. 'answer for a build they no longer describe')
    end

    -- BeamMP's record first: the only source for a car from a saved config.
    local mpParts, mpWhy = partsFromMP(vid)
    if mpParts then
      local c = 0
      for _ in pairs(mpParts) do c = c + 1 end
      local freed, n = {}, 0
      for slot in pairs(mpParts) do
        if isCosmeticSlot(slot) then
          n = n + 1
          if n <= 12 then freed[#freed + 1] = slot end
        end
      end
      garage.pcCache = {
        vid = vid, digest = '-', len = 0,
        parts = digestOf(mpParts, true), count = c, from = 'mp',
      }
      log('I', 'raceManager', 'Read ' .. c .. ' parts from the BeamMP spawn '
        .. 'record (' .. tostring(mpWhy) .. '); ' .. n .. ' left free as '
        .. 'livery: ' .. (n > 0 and table.concat(freed, ' ') or 'NONE'))
      return
    end

    -- BeamMP's vehicle record carries no configuration (only the spawn EVENT
    -- does); kept, guarded, in case a future build keeps it.
    log('D', 'raceManager', 'BeamMP spawn record has no configuration ('
      .. tostring(mpWhy) .. '); using the spawn configuration instead')

    -- NO FALLING BACK ACROSS SOURCES: the tree enumerates different slots than
    -- the spawn record, so the digest would move on a respray and the car be
    -- removed. Declare nothing instead (never an offender), cached as a refusal
    -- so an inline configuration is not re-read every poll.
    if garage.mpDropped[key] then
      garage.pcCache = { vid = vid, digest = '-', len = 0, parts = nil,
                         count = 0, from = 'dropped' }
      log('W', 'raceManager', 'This car was known through the BeamMP spawn '
        .. 'event and that answer is now stale, so it is UNJUDGED until it '
        .. 'respawns rather than being re-identified from a source that '
        .. 'enumerates different slots')
      return
    end

    if type(raw) ~= 'string' or raw == '' then
      -- NOT CACHED: a car one frame old has no configuration yet. Caching the
      -- miss blocked that vehicle permanently.
      garage.pcCache = nil
    else
      local fromCfg = partsFromConfigString(raw)
      garage.pcCache = {
        vid = vid, digest = digestText(raw), len = #raw,
        parts = fromCfg and digestOf(fromCfg, true) or nil,
        count = fromCfg and (function ()
          local c = 0
          for _ in pairs(fromCfg) do c = c + 1 end
          return c
        end)() or 0,
        from = 'tree',
      }
      if fromCfg then
        -- Name the slots the livery filter freed: if the paint slot is not
        -- listed, it is not called what this code thinks.
        local freed, n = {}, 0
        for slot in pairs(fromCfg) do
          if isCosmeticSlot(slot) then
            n = n + 1
            if n <= 12 then freed[#freed + 1] = slot end
          end
        end
        log('I', 'raceManager', 'Read ' .. garage.pcCache.count
          .. ' parts out of the spawn configuration; ' .. n
          .. ' left free as livery: ' .. (n > 0 and table.concat(freed, ' ')
            or 'NONE -- a paint or plate change will be treated as a part'))
      else
        -- Not silent: an empty parts digest matches every car, so log why.
        log('W', 'raceManager', 'Could not read parts out of the spawn '
          .. 'configuration (' .. #raw .. ' bytes), and BeamMP had none either ('
          .. tostring(mpWhy) .. ') -- the Parts lock has nothing to compare. '
          .. 'It begins: ' .. raw:sub(1, 120))
      end
    end
  end
  if not (garage.pcCache and garage.pcCache.vid == vid) then readSpawnConfig() end
  notes[#notes + 1] = 'pc=' .. (garage.pcCache and garage.pcCache.len > 0 and garage.pcCache.len or 'none')
    .. ((garage.pcCache and garage.pcCache.parts) and ('/' .. garage.pcCache.count .. 'p') or '')

  local detail = ' [' .. table.concat(notes, ', ') .. ']'

  -- No source at all is a different failure from every source being empty:
  -- "try again" would be wrong advice.
  if offered == 0 then
    log('E', 'raceManager', 'No vehicle configuration source on this build')
    return nil, 'This game build exposes no vehicle configuration to read' .. detail
  end

  -- The spawn config is a FALLBACK: a spawn-time snapshot that outranked the
  -- live tree hid a part swapped afterwards. Only used when the tree is unread.
  if not pd and garage.pcCache and garage.pcCache.parts then
    pd = garage.pcCache.parts
  end

  -- BOTH HALVES OR NEITHER, and '0:0:0:0' is not a parts digest. The parts
  -- arrive first and the tuning a moment later, so declaring early produced two
  -- signatures for one untouched car, and an approved car was removed. Declare
  -- nothing until both are real: no declaration is "no verdict", never an
  -- offender.
  if pd == '0:0:0:0' then pd = nil end

  if not pd or not vd then
    -- Ask the car to report, so the next press has something to read.
    requestVehicleParts(veh, userAsked)
    -- Silent: the two-second poll runs this too, and logging buried the
    -- vehicle-side answers. The caller tells a person who pressed something.
    return nil, 'Reading the vehicle, press again in a moment' .. detail
  end

  -- partsSig is Parts mode, which promises free tuning: the parts digest and
  -- nothing a re-tune can move. The byte layout matches entries already on disk.
  local partsSig = 'model=' .. model .. '|pd=' .. pd
  -- STRICT IS PARTS PLUS TUNING, NOTHING ELSE. A hash of the raw partConfig
  -- (which includes livery) made Strict block paint and plates.
  local sig = partsSig .. '|vd=' .. (vd or '0:0:0:0')
  source = source or 'digest'
  configName = configName or nil
  return {
    model    = model,
    label    = configName and (model .. ' - ' .. configName) or model,
    partsSig = partsSig,
    sig      = sig,
    vid      = vid,
    -- Which source answered, for the log.
    source   = source,
    -- The saved config, for the log and a client that has the same file.
    pc       = configPc,
    -- What the car IS: the only field another machine can build it from.
    cfg      = spawnCfg,
  }
end

-- A SIGNATURE HAS TO HOLD STILL BEFORE ANYBODY IS JUDGED ON IT. Every source
-- (spawn config parts, the car's tuning, BeamMP's record) reads empty for a
-- moment after a car appears, and each transition is a new signature the server
-- would refuse. So nothing is judged until it repeats SETTLE_POLLS polls
-- running; meanwhile nothing is declared, which is never an offender.

-- The current signature once it has stopped moving, else nil and a reason.
local function settledConfig(userAsked)
  local cfg, why = localVehicleConfig(userAsked)
  if not cfg then
    garage.settleSig, garage.settleCount = nil, 0
    return nil, why
  end
  if cfg.sig == garage.settleSig then
    garage.settleCount = garage.settleCount + 1
  else
    garage.settleSig, garage.settleCount = cfg.sig, 1
  end
  if garage.settleCount < garage.SETTLE_POLLS then
    return nil, 'Reading the vehicle, press again in a moment [settling '
      .. garage.settleCount .. '/' .. garage.SETTLE_POLLS .. ']'
  end
  return cfg
end

-- Last signature declared to the server, so the poll only talks on a change.
local lastReportedSig, configCheckLeft

-- Exposed for tests/garage_test.lua: the digest decides whether a car may race.
function M.digestForTest(t, skipCosmetic) return digestOf(t, skipCosmetic) end

-- THE CAR'S ANSWER: two digests, called by name from the vehicle VM. Anything
-- not shaped like four colon-separated numbers is discarded.
function M.onVehicleDigest(partsDigest, varsDigest)
  local function clean(d)
    d = tostring(d or '')
    return d:match('^%d+:%d+:%d+:%d+$') and d or nil
  end
  local pd, vd = clean(partsDigest), clean(varsDigest)
  if not pd then return end
  local veh = ownVehicle()
  local before = garage.vehParts and garage.vehParts.pd
  garage.vehParts = {
    vid = veh and vehicleId(veh),
    pd  = pd,
    vd  = vd or '0:0:0:0',
  }
  garage.vehProbe = 'digest'
  -- A car that answers keeps its budget, so a part change shows up.
  garage.probesLeft = 3
  if before ~= pd then
    log('I', 'raceManager', 'Vehicle build digest: ' .. pd
      .. (before and (' (was ' .. before .. ')') or ''))
    -- The server holds the OLD build: re-declare now.
    lastReportedSig = nil
  end
end

function M.onVehicleProbe(status)
  garage.vehProbe = tostring(status or '?')
  log('I', 'raceManager', 'Vehicle probe: ' .. garage.vehProbe)
end

-- Retained entry point: a queued call from an older client build must not land
-- on a nil. Stores exactly what onVehicleDigest does, through digestOf.
function M.onVehicleParts(cfg)
  if type(cfg) ~= 'table' or type(cfg.parts) ~= 'table' then return end
  if next(cfg.parts) == nil then return end      -- still nothing: keep waiting
  M.onVehicleDigest(digestOf(cfg.parts, true), digestOf(cfg.vars))
end

local function reportVehicleConfig(force)
  if not inMultiplayer() then return end
  local cfg = settledConfig()
  if not cfg then return end
  -- Keyed on the FULL signature: the client is not told the mode, and an admin
  -- may switch to strict mid-evening.
  if not force and cfg.sig == lastReportedSig then return end
  lastReportedSig = cfg.sig
  -- Logged on every CHANGE, with WHAT MOVED: parts moving on a paint change is a
  -- missed livery slot; nothing moving while refused is a stale garage entry.
  local moved = 'first'
  if garage.lastDeclared then
    local wasP, nowP = garage.lastDeclared:match('|pd=([^|]*)'), cfg.sig:match('|pd=([^|]*)')
    local wasV, nowV = garage.lastDeclared:match('|vd=([^|]*)'), cfg.sig:match('|vd=([^|]*)')
    local bits = {}
    if wasP ~= nowP then bits[#bits + 1] = 'PARTS' end
    if wasV ~= nowV then bits[#bits + 1] = 'TUNING' end
    moved = #bits > 0 and table.concat(bits, '+') or 'nothing'
  end
  garage.lastDeclared = cfg.sig
  log('I', 'raceManager', 'Declared to the server [' .. tostring(cfg.source)
    .. ', changed: ' .. moved .. ']: ' .. tostring(cfg.sig))
  TriggerServerEvent('RM_VehicleConfig', jsonEncode({
    vid = cfg.vid, model = cfg.model, label = cfg.label,
    sig = cfg.sig, partsSig = cfg.partsSig,
    game = gameVersion(),
  }))
end

-- A car appeared: re-declare it shortly, not on this frame (its parts are not
-- loaded yet). lastReportedSig is cleared so a respawn counts as a change.
function D.armReport()
  lastReportedSig = nil
  configCheckLeft = 1.0
  -- Everything cached belongs to the car that went away; ids get reused.
  garage.vehParts = nil
  garage.pcCache = nil
  garage.settleSig, garage.settleCount = nil, 0
  -- A fresh question budget per car.
  garage.probesLeft = 3
  -- Not asked here: a part change rebuilds the vehicle and can fire this more
  -- than once; the poll asks a second later, when the car can answer.
  garage.probeLeft = 1.0
end

-- Polls the configuration on a slow timer: no single reliable GE event covers
-- spawns, swaps and re-tunes across BeamNG versions.
function D.update(dt)
  if not inMultiplayer() then return end
  -- Installed from the poll: MPVehicleGE may not exist at load. No-op once hooked.
  watchMPSpawns()
  if garage.probeLeft > 0 then garage.probeLeft = garage.probeLeft - dt end
  configCheckLeft = configCheckLeft - dt
  if configCheckLeft > 0 then return end
  configCheckLeft = 2.0
  reportVehicleConfig(false)
end

-- The game's own vehicle selector, as its E key opens it (core_vehicles picks
-- the new or old menu). KEPT: the old menu's hook, for a build without it.
function M.openVehicleSelector()
  if core_vehicles and type(core_vehicles.openSelectorUI) == 'function'
     and pcall(core_vehicles.openSelectorUI) then
    return
  end
  guihooks.trigger('MenuOpenModule', 'vehicleselect')
end

-- Admin action: capture the car being driven right now and add it to the
-- server's Garage List.
function M.whitelistCurrentVehicle()
  if not inMultiplayer() then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'The Garage List needs a BeamMP server' })
    return
  end
  -- userAsked: may question the car past the poll's budget. Settled too, or the
  -- entry stops matching the car a second later.
  local cfg, why = settledConfig(true)
  if not cfg then
    guihooks.trigger('RaceManagerEditorMsg', { msg = why or 'Get in a vehicle first' })
    -- Logged per press, not per poll.
    log('W', 'raceManager', 'Whitelist refused: ' .. tostring(why))
    return
  end
  -- The car travels with the capture. The server stores it but never puts it on
  -- the state broadcast (garage.snapshot ships a flag).
  TriggerServerEvent('RM_WhitelistVehicle', jsonEncode({
    model = cfg.model, label = cfg.label,
    sig = cfg.sig, partsSig = cfg.partsSig, game = gameVersion(),
    pc = cfg.pc, cfg = cfg.cfg,
  }))
  if type(cfg.cfg) ~= 'table' then
    -- Said out loud: without parts only the capturing admin can spawn it.
    log('W', 'raceManager', 'Whitelisted without a spawnable configuration: '
      .. 'drivers on other machines cannot take this car')
  else
    -- The paint layers are counted: a silent empty read cost the colour once.
    local layers = type(cfg.cfg.paints) == 'table' and #cfg.cfg.paints or 0
    log('I', 'raceManager', 'Captured configuration: '
      .. tostring(cfg.cfg.parts and (function ()
           local n = 0
           for _ in pairs(cfg.cfg.parts) do n = n + 1 end
           return n
         end)() or 0) .. ' parts, ' .. layers .. ' paint layer(s)')
    if layers == 0 then
      log('W', 'raceManager', 'No paint could be read off this car, so the entry '
        .. 'will spawn in the model default colour. Run '
        .. 'raceManager.diagnoseVehicleConfig() to see which colour fields this '
        .. 'build exposes')
    end
  end
  -- The captured signature in full, beside the "Declared to the server" lines:
  -- same string means the list is at fault, a different one shows which half.
  log('I', 'raceManager', 'Whitelisting current vehicle: ' .. cfg.label
    .. ' (read from ' .. tostring(cfg.source) .. ')')
  garage.lastCaptured = cfg.sig
  log('I', 'raceManager', 'Captured signature: ' .. tostring(cfg.sig))
end

-- Console diagnosis for a refused Whitelist: raceManager.diagnoseVehicleConfig()
-- Prints what every configuration source answers, which the panel cannot.
function M.diagnoseVehicleConfig()
  local function line(s) log('I', 'raceManager', s); print('[PhoenixRM] ' .. s) end
  local function describe(cfg)
    if type(cfg) ~= 'table' then return 'not a table (' .. type(cfg) .. ')' end
    local np, nv = 0, 0
    if type(cfg.parts) == 'table' then for _ in pairs(cfg.parts) do np = np + 1 end end
    if type(cfg.vars)  == 'table' then for _ in pairs(cfg.vars)  do nv = nv + 1 end end
    return np .. ' parts, ' .. nv .. ' vars, name=' .. tostring(configDisplayName(cfg))
  end

  line('--- vehicle configuration diagnosis ---')
  line('multiplayer: ' .. tostring(inMultiplayer()))
  local veh = ownVehicle()
  line('ownVehicle: ' .. (veh and 'yes' or 'NO -- nothing to read'))
  local attached = playerVehicle()
  line('attached vehicle id: ' .. tostring(attached and vehicleId(attached))
    .. ', own vehicle id: ' .. tostring(veh and vehicleId(veh)))

  if core_vehicle_partmgmt and core_vehicle_partmgmt.getConfig then
    local ok, cfg = pcall(core_vehicle_partmgmt.getConfig)
    line('core_vehicle_partmgmt.getConfig: ' .. (ok and describe(cfg)
      or ('RAISED: ' .. tostring(cfg))))
  else
    line('core_vehicle_partmgmt.getConfig: ABSENT on this build')
  end

  local vid = veh and vehicleId(veh)
  if core_vehicle_manager and core_vehicle_manager.getVehicleData then
    if vid then
      local ok, data = pcall(core_vehicle_manager.getVehicleData, vid)
      line('core_vehicle_manager.getVehicleData(' .. tostring(vid) .. '): '
        .. (ok and (type(data) == 'table' and describe(data.config)
                    or 'not a table (' .. type(data) .. ')')
            or ('RAISED: ' .. tostring(data))))
    else
      line('core_vehicle_manager.getVehicleData: no vehicle id to ask about')
    end
  else
    line('core_vehicle_manager.getVehicleData: ABSENT on this build')
  end

  local cfg, why = localVehicleConfig()
  if cfg then
    line('RESOLVED via ' .. tostring(cfg.source) .. ': ' .. cfg.label)
    line('signature: ' .. cfg.sig:sub(1, 200))
  else
    line('REFUSED: ' .. tostring(why))
  end

  -- The source that answered for the parts.
  local pcc = garage.pcCache
  -- The colour, field by field: an absent field and a rejected read look the
  -- same from the panel.
  do
    local bits = {}
    for _, paintField in ipairs({ 'color', 'colorPalette0', 'colorPalette1' }) do
      local got = nil
      pcall(function ()
        local c = veh and veh[paintField]
        got = (type(c) == 'nil') and 'absent' or (type(c.x) == 'number' and 'ok' or ('no .x (' .. type(c) .. ')'))
      end)
      bits[#bits + 1] = paintField .. '=' .. tostring(got or 'raised')
    end
    local paints = D.paintsFrom(veh)
    line('paint: ' .. (paints and (#paints .. ' layer(s)') or 'NONE -- the car will '
      .. 'spawn in the model default colour') .. '  [' .. table.concat(bits, ', ') .. ']')
    line('  createVehiclePaint: ' .. type(createVehiclePaint)
      .. ', stringToTable: ' .. type(stringToTable))
  end
  line('spawn config: ' .. tostring(pcc and pcc.from or 'none')
    .. ', ' .. tostring(pcc and pcc.count or 0) .. ' parts')
  line('--- end ---')
end

function M.clearGarage()
  if inMultiplayer() then TriggerServerEvent('RM_ClearGarage', '') end
end

function M.removeGarageEntry(index)
  index = math.floor(tonumber(index) or 0)
  if index < 1 then return end
  if inMultiplayer() then
    TriggerServerEvent('RM_RemoveGarageEntry', jsonEncode({ index = index }))
  end
end

function M.setGarageEnforce(enabled)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageEnforce', jsonEncode({ enabled = enabled and true or false }))
  end
end

-- How much of a car the server matches: 'model' (the model alone; parts and
-- tuning free), 'parts' (tuning and paint free) or 'strict' (parts plus tuning).
function M.setGarageMode(mode)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageMode', jsonEncode({ mode = tostring(mode or '') }))
  end
end

-- An entry's class. Empty clears it.
function M.setGarageClass(index, class)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageClass', jsonEncode({
      index = math.floor(tonumber(index) or 0),
      class = tostring(class or ''),
    }))
  end
end

-- The Garage List, sent on its own when it changes.
function M.onGarage(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  if not fromCurrentServer(data) then return end
  guihooks.trigger('RaceManagerGarage', data)
  onGarage(data)
end

-- A Garage List entry's display name. Empty shows the captured label again.
-- `was` is the name on screen, so the server can refuse if the list moved.
function M.setGarageName(index, name, was)
  if inMultiplayer() then
    TriggerServerEvent('RM_SetGarageName', jsonEncode({
      index = math.floor(tonumber(index) or 0),
      name = tostring(name or ''), was = tostring(was or ''),
    }))
  end
end

-- TAKE A CAR OFF THE GARAGE LIST (anyone may). Asked for by index; the server
-- sends the car back on RM_GarageCar. The parts never ride the state broadcast,
-- which carries the list three times a second.
function M.takeGarageCar(index, replace)
  index = math.floor(tonumber(index) or 0)
  if index < 1 then return end
  if not inMultiplayer() then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'The Garage List needs a BeamMP server' })
    return
  end
  if not (core_vehicles and core_vehicles.replaceVehicle and core_vehicles.spawnNewVehicle) then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'This game build cannot spawn a vehicle' })
    return
  end
  -- Swap or add is a local question, so it is remembered rather than sent.
  garage.takeReplace = (replace == true or replace == 1)
  TriggerServerEvent('RM_TakeGarageCar', jsonEncode({ index = index }))
end

-- The server's answer: one entry with its car. `cfg` (parts and tuning) builds
-- it anywhere; `pc` is the fallback for older entries and spawns the model
-- default on a machine without the file.
function D.onGarageCar(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  if not fromCurrentServer(data) then return end
  if type(data.message) == 'string' and data.message ~= '' then
    guihooks.trigger('RaceManagerEditorMsg', { msg = data.message })
    return
  end
  local model = tostring(data.model or '')
  if model == '' then return end

  -- Encoded or already decoded, depending on the BeamMP build.
  local config, fromParts = nil, false
  local raw = data.cfg
  if type(raw) == 'string' and raw ~= '' then
    local okC, decoded = pcall(jsonDecode, raw)
    raw = okC and decoded or nil
  end
  if type(raw) == 'table' and type(raw.parts) == 'table' then
    config, fromParts = raw, true
  end
  if not config and type(data.pc) == 'string' and data.pc ~= '' then
    config = data.pc
  end
  if not config then
    guihooks.trigger('RaceManagerEditorMsg',
      { msg = 'That garage entry has no configuration to spawn' })
    return
  end

  -- THE PAINT GOES IN THE OPTIONS: spawn.setVehicleObject reads options.paint,
  -- paint2 and paint3 and never the config's paints.
  local opts = { config = config }
  if type(config) == 'table' and type(config.paints) == 'table' then
    opts.paint  = config.paints[1]
    opts.paint2 = config.paints[2]
    opts.paint3 = config.paints[3]
  end
  local replace = garage.takeReplace == true
  local spawned, err = pcall(function ()
    if replace then
      core_vehicles.replaceVehicle(model, opts)
    else
      core_vehicles.spawnNewVehicle(model, opts)
    end
  end)
  if not spawned then
    log('E', 'raceManager', 'Could not take garage car ' .. model .. ': ' .. tostring(err))
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'The game refused that spawn' })
    return
  end
  log('I', 'raceManager', (replace and 'Replaced with ' or 'Spawned ') .. model
    .. ' from ' .. (fromParts and 'its stored parts' or ('the saved file ' .. tostring(config))))
  if not fromParts then
    -- A missing file spawns a stock car, which looks like the wrong car.
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'That entry predates stored parts: '
      .. 'if this is not the right car, an admin should re-capture it' })
  end
  D.unstickUi()
  -- The new car re-declares itself through the config poll.
end

-- A GAMEPAD THAT ONLY HAS PEDALS. Joining a server, the UI router's "play"
-- transition can time out (route_mounted_not_acknowledged), leaving UINav with
-- the pad: only the triggers reach the car. The vehicle selector ends with
-- navigate("play"), which fixes it; a garage spawn does the same, but only when
-- the router is stuck, since navigating a healthy UI bounces what is open.
function D.unstickUi()
  if not garage.uiPlayStuck then return end
  local router = extensions and extensions.ui_router
  if not (router and router.navigate) then return end
  garage.uiPlayStuck = false
  local ok = pcall(router.navigate, 'play')
  log('I', 'raceManager', 'UI was stuck short of "play" after joining; re-entered it'
    .. (ok and '' or ' (navigate threw)'))
end

-- Router hooks. A timed-out "play" marks the UI stuck; any transition that
-- commits afterwards means it is not. The commit hook fires before the mount
-- ack, so the timeout that follows it still lands last and wins.
function M.routeChangeCancelled(payload)
  local to = type(payload) == 'table' and payload.toRoute
  if type(to) == 'table' and to.name == 'play'
     and payload.reason ~= 'navigation_replaced' then
    garage.uiPlayStuck = true
  end
end

function M.onAfterRouteChange()
  garage.uiPlayStuck = false
end

-- Named garage sets: one click restores a series' approved list. The server
-- owns the naming rules.
function M.saveGarageSet(name)
  if inMultiplayer() then
    TriggerServerEvent('RM_SaveGarageSet', jsonEncode({ name = tostring(name or '') }))
  end
end

-- `append` MERGES the set into the list (a multi-class night). The server owns
-- matching modes, duplicates and the cap.
function M.loadGarageSet(name, append)
  if inMultiplayer() then
    TriggerServerEvent('RM_LoadGarageSet', jsonEncode({
      name = tostring(name or ''), append = append == true,
    }))
  end
end

function M.deleteGarageSet(name)
  if inMultiplayer() then
    TriggerServerEvent('RM_DeleteGarageSet', jsonEncode({ name = tostring(name or '') }))
  end
end

-- The server ordered this client to drop a refused car. The server cannot:
-- MP.RemoveVehicle wants BeamMP's own vehicle id, not veh:getID(). Not
-- removeLocalVehicle(), which would respawn the car at session end.
local function deleteOwnVehicleNow()
  local veh = ownVehicle()
  if not veh then return false end
  local attached = playerVehicle()
  -- removeCurrent deletes the ATTACHED car, so only once it is known to be ours.
  if core_vehicles and core_vehicles.removeCurrent
      and attached and vehicleId(attached) == vehicleId(veh) then
    if pcall(core_vehicles.removeCurrent) then return true end
  end
  return pcall(function () veh:delete() end)
end

-- --- Module 4: the server refused this client's vehicle/setup --------------
-- `remove`: the car goes, here (the server cannot delete it). Without it (an
-- admin racing) the driver is told and listed but keeps the car, since an
-- unapproved car must be drivable to be captured.
function D.onVehicleRejected(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  local msg = (ok and type(data) == 'table' and data.message)
    and tostring(data.message) or 'Vehicle/Setup not allowed in this session.'
  local detail = (ok and type(data) == 'table' and data.detail) and tostring(data.detail) or ''
  local remove = ok and type(data) == 'table' and data.remove == true
  guihooks.trigger('RaceManagerVehicleError', { message = msg, detail = detail })
  -- The detail rides as `sub` for the HUD copy.
  pushNotice('vehicle', msg, { sub = detail ~= '' and detail or nil })
  local gone = false
  if remove then gone = deleteOwnVehicleNow() end
  log('W', 'raceManager', 'Vehicle rejected by the server: ' .. msg .. ' (' .. detail .. ')'
    .. (remove and (gone and ' [car deleted]' or ' [CAR NOT DELETED]') or ' [advisory only]'))

  -- Which rejection? Declaring exactly what was captured: the list lacks this
  -- car (re-capture). Moved since capture: the identity is drifting, and
  -- re-capturing will not hold.
  if garage.lastCaptured then
    if garage.lastDeclared == garage.lastCaptured then
      log('W', 'raceManager', 'The car is declaring exactly what was captured ('
        .. tostring(garage.lastCaptured) .. '), so its identity is STABLE: this '
        .. 'is a Garage List that does not contain this car')
    else
      log('E', 'raceManager', 'THE SIGNATURE MOVED since it was captured. '
        .. 'captured: ' .. tostring(garage.lastCaptured)
        .. ' | declaring: ' .. tostring(garage.lastDeclared)
        .. ' -- re-capturing will not hold while it keeps moving')
    end
  else
    log('W', 'raceManager', 'Nothing was captured from this client, so there is '
      .. 'nothing to compare: whitelist this car (with enforcing OFF) and the '
      .. 'next rejection will say whether its identity holds still')
  end
end

function D.onGarageResult(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  editorMsg(tostring(data.message or ''))
  guihooks.trigger('RaceManagerGarageResult', data)
end

-- No server to declare to: the next one hears about this car again.
function D.forgetReport() lastReportedSig = nil end

function D.init(h)
  fromCurrentServer, inMultiplayer = h.fromCurrentServer, h.inMultiplayer
  ownVehicle, playerVehicle, vehicleId = h.ownVehicle, h.playerVehicle, h.vehicleId
  pushNotice, editorMsg, onGarage = h.pushNotice, h.editorMsg, h.onGarage
  garage, lastReportedSig, configCheckLeft = freshState(), nil, 0
end

return D
