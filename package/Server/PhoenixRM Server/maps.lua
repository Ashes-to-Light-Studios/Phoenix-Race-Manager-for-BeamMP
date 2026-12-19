-- Race Manager: MAP SWITCHING, as its own module.
--
-- INSTANT WHEN THE MAP IS ALREADY LOADED. BeamMP hands every joining player the
-- map in its settings, and MP.Set changes that setting in the running server
-- (3.6+ for MP.Get to read it back). So a stock level, or a map whose zip BeamMP
-- has listed, is a countdown, MP.Set and a kick: everyone rejoins straight onto
-- it, with no restart.
--
-- A RESTART OTHERWISE. BeamMP lists and hashes Resources/Client at startup, and
-- again only on its console's `reloadmods` (3.9+): any other zip moved in later
-- is never offered to anybody. So a map waiting in custom_maps/ means moving the
-- map zips, rewriting the Map line in ServerConfig.toml, and restarting. That
-- half is hosttools.lua's, which a hosted install does not have: there such a
-- map is refused, with how to load it (needsLoading).
--
-- THE PIN. A game panel (Pterodactyl, Pelican) rewrites the Map line from its
-- own setting every time it starts the server, so a map chosen in game would
-- not survive a restart. Data/mapPin.json remembers it, with the map the
-- server started on at the time; at the next start, if the panel put that one
-- back, the chosen map is set again. If the setting changed since, the owner
-- changed it on purpose, and it wins.
--
-- NOTHING GLOBAL AT FILE SCOPE. BeamMP runs every .lua in the plugin folder on
-- its own, alphabetically, and "maps" sorts AFTER "main". A handler defined at
-- file scope would be redefined by that second, never-initialised copy on top
-- of the one main.lua set up, and every map command would hit nil upvalues.
-- So the handlers are installed by init(). derby.lua and drag.lua get away
-- with file-scope handlers only because they sort before main.lua.
--
-- THE MAP STORE IS THE MANAGEMENT TOOL'S: inactive map zips wait in
-- custom_maps/ beside the executable, the active one sits in Resources/Client.
-- Using the same folders keeps the tool's own map list right after a switch.
--
-- VOTING lets a driver call a switch; it passes at CFG.mapVotePercent of
-- everyone connected. Admins switch at will, call votes, stop them, and lock
-- voting with CFG.mapVoting.

local M = {}
local host

-- Relative to the server's working directory, which is where BeamMP keeps
-- ServerConfig.toml. Tests point `root` at a scratch folder.
M.paths = {
  root   = '',
  config = 'ServerConfig.toml',
  store  = 'custom_maps',
  data   = 'Resources/Server/PhoenixRM Server/Data',
}

-- hosttools.lua puts the process calls in here. Without it there is no
-- restarting from this file, and only loaded maps can be switched to.
M.sys = { getenv = os.getenv }
M.restarts = false

-- Seconds of warning before everyone is disconnected.
M.COUNTDOWN = 10
-- Seconds between the kick and the file work, so the server has closed any
-- download streams that would hold a zip open and block the move.
M.SETTLE = 2
-- A server down longer than this after stopping itself was not restarted by
-- its host: somebody started it by hand.
M.SLOW_RESTART = 180

-- Stock levels, from content/levels of BeamNG 0.41. Level names are the ones
-- the Management Tool writes, so a map chosen in either place matches the
-- per-map layout files. `gridmap` is left out: its zip has no level any more.
-- A level's folder is not always its title: North Cascades is snowy_mountain.
M.STOCK = {
  { 'automation_test_track', 'Automation Test Track' },
  { 'cliff',                 'Cliff' },
  { 'derby',                 'Derby' },
  { 'driver_training',       'Driver Training' },
  { 'east_coast_usa',        'East Coast USA' },
  { 'glow_city',             'Glow City' },
  { 'gridmap_v2',            'Gridmap v2' },
  { 'hirochi_raceway',       'Hirochi Raceway' },
  { 'industrial',            'Industrial' },
  { 'italy',                 'Italy' },
  { 'johnson_valley',        'Johnson Valley' },
  { 'jungle_rock_island',    'Jungle Rock Island' },
  { 'small_island',          'Small Island' },
  { 'smallgrid',             'Small Grid' },
  { 'snowy_mountain',        'North Cascades' },
  { 'utah',                  'Utah' },
  { 'west_coast_usa',        'West Coast USA' },
}

-- idle | countdown | kicking | restarting | staged
M.state = { phase = 'idle' }
M.last = nil        -- how the previous switch ended, shown on the Admin tab
M.zipCache = {}     -- [path] = { size = bytes, levels = { ... } }
-- What this server process started with: { at, map, zips = { [zip] = true } }.
-- Taken once, the first time it is asked for (warm, at onInit), and kept on the
-- module, so a hot reload of the plugin files does not take it again.
M.boot = nil
M.warmed = nil      -- the pin and the restart record are read once per process
M.pin = nil         -- { to, label, base, at }: the map chosen in game, see the top
M.pinned = nil      -- { to, base } once this start set the pinned map again
M.hostRestart = nil -- { secs, auto, at }: how long the last self-stop was down
M.setBlocked = nil  -- MP.Set was refused by the host (seen, not configured)

-- ---------------------------------------------------------------------------
-- Files
-- ---------------------------------------------------------------------------
local function at(p)
  if M.paths.root == '' then return p end
  return M.paths.root .. '/' .. p
end

local function readFile(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local s = f:read('a')
  f:close()
  return s
end

local function exists(path)
  local f = io.open(path, 'rb')
  if f then f:close(); return true end
  return false
end

-- A few tries a few tenths apart. A handle left by the Management Tool's
-- config read or a download stream fails a rename for a moment, not for good.
local function pause(seconds)
  local stop = os.clock() + seconds
  while os.clock() < stop do end
end

-- BeamMP's FS.Rename replaces an existing destination on Windows; os.rename
-- does not. The destination is checked afterwards either way, because the two
-- disagree about what they return.
local function rename(from, to)
  for try = 1, 4 do
    if FS and FS.Rename then
      pcall(FS.Rename, from, to)
    else
      os.rename(from, to)
    end
    if exists(to) and not exists(from) then return true end
    if try < 4 then pause(0.25) end
  end
  return false
end

local function move(from, to)
  if not exists(from) then return false, from .. ' is missing' end
  if exists(to) then return false, to .. ' already exists' end
  if not rename(from, to) then return false, 'could not move ' .. from .. ' to ' .. to end
  return true
end

-- The config's ResourceFolder, so a server that renamed Resources still works.
local function resourceFolder()
  local text = readFile(at(M.paths.config)) or ''
  return text:match('\n[ \t]*ResourceFolder[ \t]*=[ \t]*"([^"\r\n]+)"') or 'Resources'
end

local function clientDir() return at(resourceFolder() .. '/Client') end
local function storeDir() return at(M.paths.store) end

local function zipsIn(dir)
  local out = {}
  local ok, names = pcall(host.listDirectory, dir)
  for _, name in ipairs(ok and names or {}) do
    if name:lower():match('%.zip$') then out[#out + 1] = name end
  end
  table.sort(out, function (a, b) return a:lower() < b:lower() end)
  return out
end

-- ---------------------------------------------------------------------------
-- Which levels a zip holds
-- ---------------------------------------------------------------------------
-- Every levels/<name>/info.json in the central directory. Only the tail and
-- the directory are read, never the archive: map zips run to gigabytes.
-- The level folder name is NOT the zip name (DardsBarkRiverInternational.zip
-- holds bark_river_sc), which is why this has to open them at all.
function M.zipLevels(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local size = f:seek('end')
  local hit = M.zipCache[path]
  if hit and hit.size == size then f:close(); return hit.levels end
  local levels = {}
  M.zipCache[path] = { size = size, levels = levels }
  if not size or size < 22 then f:close(); return levels end

  -- End of central directory: 22 bytes plus a comment of up to 64 KB.
  local tailLen = math.min(size, 22 + 65535)
  f:seek('set', size - tailLen)
  local tail = f:read(tailLen) or ''
  local eocd, from = nil, 1
  while true do
    local i = tail:find('PK\5\6', from, true)
    if not i then break end
    eocd, from = i, i + 1
  end
  if not eocd or #tail - eocd + 1 < 22 then f:close(); return levels end
  local count, cdSize, cdOffset = string.unpack('<I2I4I4', tail, eocd + 10)

  -- ZIP64: the real numbers are in a second record the locator points at.
  if count == 0xFFFF or cdSize == 0xFFFFFFFF or cdOffset == 0xFFFFFFFF then
    local loc = eocd - 20
    if loc >= 1 and tail:sub(loc, loc + 3) == 'PK\6\7' then
      f:seek('set', (string.unpack('<I8', tail, loc + 8)))
      local rec = f:read(56)
      if rec and #rec == 56 and rec:sub(1, 4) == 'PK\6\6' then
        count, cdSize, cdOffset = string.unpack('<I8I8I8', rec, 33)
      end
    end
  end
  -- A directory this large is a corrupt number, not a map.
  if cdSize <= 0 or cdSize > 64 * 1024 * 1024 or cdOffset + cdSize > size then
    f:close()
    return levels
  end
  f:seek('set', cdOffset)
  local cd = f:read(cdSize) or ''
  f:close()

  local seen, p = {}, 1
  for _ = 1, count do
    if p + 45 > #cd or cd:sub(p, p + 3) ~= 'PK\1\2' then break end
    local nameLen, extraLen, commentLen = string.unpack('<I2I2I2', cd, p + 28)
    local name = cd:sub(p + 46, p + 45 + nameLen):gsub('\\', '/')
    local level, file = name:match('^[Ll][Ee][Vv][Ee][Ll][Ss]/([^/]+)/([^/]+)$')
    if level and file:lower() == 'info.json' and not seen[level:lower()] then
      seen[level:lower()] = true
      levels[#levels + 1] = level
    end
    p = p + 46 + nameLen + extraLen + commentLen
  end
  return levels
end

local function same(a, b)
  return type(a) == 'string' and type(b) == 'string' and a:lower() == b:lower()
end

-- ---------------------------------------------------------------------------
-- Display names
-- ---------------------------------------------------------------------------
-- A level name is often all a zip has to go by (bark_river_sc), so any map can
-- be given a name to show instead. DISPLAY ONLY: the zip, ServerConfig.toml and
-- every per-map file in Data keep the level name.
--
-- Data/mapNames.json maps level name to label. Re-read whenever the list is
-- built, so a hand edit shows on the next Refresh. A file that does not parse
-- is never written over.
M.MAX_LABEL = 40
M.names = nil       -- [lower level name] = { name, label }
M.namesOk = true

local function namesPath() return at(M.paths.data .. '/mapNames.json') end

-- Control characters out, spaces collapsed. nil for nothing left.
-- VALID UTF-8 ONLY, cut on a character: Util.JsonEncode throws on a broken
-- byte, and the label rides every RM_Maps push.
function M.cleanLabel(raw)
  if type(raw) ~= 'string' then return nil end
  local s = raw:gsub('%c', ' ')
  if not utf8.len(s) then s = s:gsub('[\128-\255]', '') end
  s = s:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
  if s == '' then return nil end
  if utf8.len(s) > M.MAX_LABEL then
    s = s:sub(1, utf8.offset(s, M.MAX_LABEL + 1) - 1):gsub(' $', '')
  end
  return s
end

function M.loadNames()
  local names, ok = {}, true
  local text = readFile(namesPath())
  if text then
    local parsed, data = pcall(host.jsonParse, text)
    ok = parsed and type(data) == 'table'
    for k, v in pairs(ok and data or {}) do
      local label = type(k) == 'string' and M.cleanLabel(v)
      if label then names[k:lower()] = { name = k, label = label } end
    end
    if not ok then
      print('[RaceManager] Could not parse ' .. namesPath()
        .. ': map display names are off until it is fixed. It is left as it is.')
    end
  end
  M.names, M.namesOk = names, ok
  return names
end

-- The last name removed takes the file with it: an empty table writes as [].
local function saveNames()
  local out, any = {}, false
  for _, e in pairs(M.names) do out[e.name] = e.label; any = true end
  if not any then
    host.removeFile(namesPath())
    return readFile(namesPath()) == nil
  end
  host.makeDirectory(at(M.paths.data))
  return host.writeFile(namesPath(), host.jsonStringify(out)) ~= nil
end

local function stockLabel(name)
  for _, s in ipairs(M.STOCK) do
    if same(s[1], name) then return s[2] end
  end
end

function M.labelFor(name)
  if type(name) ~= 'string' then return name end
  local e = (M.names or M.loadNames())[name:lower()]
  return e and e.label or stockLabel(name) or name
end

-- ---------------------------------------------------------------------------
-- The catalog
-- ---------------------------------------------------------------------------
-- Every map this server can be switched to:
--   { name, label, default, custom, zip, where = 'client' | 'store' | 'stock', current }
-- A map zip wins a level name over the stock level of the same name, since it
-- is what the clients would load. Resources/Client wins over custom_maps.
M.told = {}
function M.catalog()
  M.loadNames()
  local current = host.getCurrentMap()
  local list, byName = {}, {}
  local function add(e)
    local key = e.name:lower()
    if byName[key] then
      if e.zip then
        local won = byName[key]
        local function place(m) return (m.where == 'store' and 'custom_maps/' or 'Resources/Client/') .. m.zip end
        local text = 'Map "' .. e.name .. '" is in both ' .. place(won) .. ' and ' .. place(e) .. '; using ' .. place(won)
        -- Once: the list is built for every request and every vote.
        if not M.told[text] then
          M.told[text] = true
          print('[RaceManager] ' .. text)
        end
      end
      return
    end
    e.current = same(e.name, current)
    local named = M.names[key]
    e.default = e.label
    e.label = named and named.label or e.label
    e.custom = named ~= nil or nil
    byName[key] = e
    list[#list + 1] = e
  end
  for _, place in ipairs({ { clientDir(), 'client' }, { storeDir(), 'store' } }) do
    for _, file in ipairs(zipsIn(place[1])) do
      for _, level in ipairs(M.zipLevels(place[1] .. '/' .. file) or {}) do
        add({ name = level, label = level, zip = file, where = place[2] })
      end
    end
  end
  for _, s in ipairs(M.STOCK) do add({ name = s[1], label = s[2], where = 'stock' }) end
  table.sort(list, function (a, b)
    local ka, kb = a.where == 'stock' and 1 or 0, b.where == 'stock' and 1 or 0
    if ka ~= kb then return ka < kb end
    return a.label:lower() < b.label:lower()
  end)
  M.catalogCache = list
  return list, byName
end

-- ---------------------------------------------------------------------------
-- What the server started with, and switching without a restart
-- ---------------------------------------------------------------------------
-- For hosttools.lua to replace: what kind of host this is, and how long a
-- self-stop has to wait on it.
function M.hosting() return { container = false, panel = false } end
function M.restartHold() return 0 end

local function boot()
  if not M.boot then
    local zips = {}
    for _, name in ipairs(zipsIn(clientDir())) do zips[name:lower()] = true end
    M.boot = { at = os.time(), map = host.getCurrentMap(), zips = zips }
  end
  return M.boot
end
function M.bootInfo() return boot() end

-- Can this server change its map while it runs? false and why: 'old' (no
-- MP.Get or MP.Set: BeamMP before 3.6), 'blocked' (the host turned MP.Set off
-- with BEAMMP_PROVIDER_DISABLE_MP_SET, or it was refused once already).
function M.liveSet()
  if not (MP.Get and MP.Set and MP.Settings and MP.Settings.Map ~= nil) then
    return false, 'old'
  end
  local env = (M.sys.getenv or os.getenv)('BEAMMP_PROVIDER_DISABLE_MP_SET')
  if M.setBlocked or (type(env) == 'string' and (env == '1' or env:lower() == 'true')) then
    return false, 'blocked'
  end
  return true
end

-- What BeamMP offers joining players, { [lower zip name] = bytes or true }.
-- BeamMP 3.9+ keeps Resources/Client/mods.json, rewritten at its start and by
-- `reloadmods`: a zip added since then switches with no restart too. An older
-- one lists the folder at its start only, and a mods.json beside it is stale.
function M.served()
  local ok, major, minor = pcall(MP.GetServerVersion)
  major, minor = tonumber(major), tonumber(minor)
  if ok and major and minor and (major > 3 or (major == 3 and minor >= 9)) then
    local text = readFile(clientDir() .. '/mods.json')
    local parsed, data = pcall(host.jsonParse, text or '')
    if text and parsed and type(data) == 'table' then
      local out = {}
      for name, mod in pairs(data) do
        if type(name) == 'string' then
          out[name:lower()] = type(mod) == 'table' and tonumber(mod.filesize) or true
        end
      end
      return out
    end
  end
  return boot().zips
end

-- A switch with no restart: a stock level, or a zip BeamMP offers. A zip
-- replaced since it was listed is not one: the download would fail its hash.
-- `served` saves reading the list again for every map.
function M.isInstant(e, served)
  if type(e) ~= 'table' or not M.liveSet() then return false end
  if e.where == 'stock' then return true end
  if e.where ~= 'client' or type(e.zip) ~= 'string' then return false end
  local size = (served or M.served())[e.zip:lower()]
  if not size then return false end
  if size == true then return true end
  local f = io.open(clientDir() .. '/' .. e.zip, 'rb')
  if not f then return false end
  local now = f:seek('end')
  f:close()
  return now == size
end

-- Why a map that is not loaded cannot be switched to from here, and what to
-- do: only without hosttools.lua, or when the map cannot be set at all.
function M.needsLoading(e)
  local live, why = M.liveSet()
  if not live then
    return why == 'blocked'
      and ('Your host does not let plugins change the map. Set ' .. e.label
        .. ' as the Map in your hosting panel, then restart the server.')
      or ('Switching the map needs BeamMP-Server 3.6 or newer. Or set ' .. e.label
        .. ' as the Map in ServerConfig.toml (or your hosting panel) and restart the server.')
  end
  if e.where == 'store' then
    return e.label .. ' is in custom_maps, which this server cannot load by itself. Move '
      .. tostring(e.zip) .. ' to Resources/Client, then type reloadmods in the server console '
      .. '(BeamMP 3.9 or newer) or restart the server.'
  end
  return e.label .. ' was added after the server started. Type reloadmods in the server '
    .. 'console (BeamMP 3.9 or newer) or restart the server, then switch again.'
end

local function dataPath(name) return at(M.paths.data .. '/' .. name) end

local function readJson(path)
  local text = readFile(path)
  if not text then return nil end
  local ok, v = pcall(host.jsonParse, text)
  return ok and type(v) == 'table' and v or nil
end

local function writeJson(path, t)
  host.makeDirectory(at(M.paths.data))
  local f = io.open(path, 'w')
  if not f then return false end
  f:write(host.jsonStringify(t))
  f:close()
  return true
end

function M.clearPin()
  if exists(dataPath('mapPin.json')) then host.removeFile(dataPath('mapPin.json')) end
  M.pin = nil
end

-- Remember a map chosen in game against the map this server started on. The
-- map it started on needs no pin.
local function writePin(target)
  local b = boot()
  if same(target.name, b.map) then return M.clearPin() end
  M.pin = { to = target.name, label = target.label, base = b.map, at = os.time() }
  writeJson(dataPath('mapPin.json'), M.pin)
end

local function cfg(key, fallback)
  local v = host.CFG and host.CFG[key]
  if v == nil then return fallback end
  return v
end

-- ---------------------------------------------------------------------------
-- State to the panel
-- ---------------------------------------------------------------------------
-- Everyone gets it, because drivers vote and need to see a switch coming.
-- Each push is the whole state except the list, which is sent only when asked
-- for: building it opens every map zip's directory.

-- One timer for the vote and the switch. BeamMP starts a second timer if the
-- same name is created twice, and every countdown would run at double speed.
local function timerOn()
  if M.ticking then return end
  M.ticking = true
  MP.CreateEventTimer('RM_MapTick', 1000)
end

local function timerOff()
  if not M.ticking then return end
  M.ticking = false
  MP.CancelEventTimer('RM_MapTick')
end

-- Voting: anyone may call one, and it passes when the yes votes reach
-- mapVotePercent of EVERYONE connected, so staying quiet counts against it.
M.VOTE_SECONDS  = 30
M.VOTE_COOLDOWN = 60    -- after a failed vote, before a driver may call another
M.vote = nil            -- { id, target, by, byAdmin, yes = {}, no = {}, left }
M.voteSeq = 0
M.voteCooldownUntil = 0

function M.tally()
  local v = M.vote
  local total, yes, no = 0, 0, 0
  for pid in pairs(MP.GetPlayers() or {}) do
    total = total + 1
    if v.yes[pid] then yes = yes + 1 elseif v.no[pid] then no = no + 1 end
  end
  local pct = tonumber(cfg('mapVotePercent', 60)) or 60
  local needed = math.max(1, math.ceil(total * pct / 100 - 1e-9))
  return yes, no, total, needed
end

local function snapshot(withList, err)
  local s, v = M.state, M.vote
  local current = host.getCurrentMap()
  local out = {
    current = current,
    phase   = s.phase,
    target  = s.target and s.target.name or nil,
    targetLabel = s.target and s.target.label or nil,
    by      = s.by,
    left    = s.left,
    method  = s.method,
    note    = s.note,
    error   = err or M.lastError,
    last    = M.last,
    restart = cfg('mapRestart', 'auto'),
    -- The hosted version: maps that are not loaded cannot be switched to.
    noRestart = not M.restarts or nil,
    container = M.hosting().container or nil,   -- what auto means
    voting  = cfg('mapVoting', true) == true,
    votePercent = cfg('mapVotePercent', 60),
    voteWait = math.max(0, M.voteCooldownUntil - os.time()),
    -- Switching with no restart, and why not when it cannot.
    instant = s.method == 'instant' or nil,
    panel   = M.hosting().panel or nil,
    pin     = M.pin and { to = M.pin.label or M.pin.to, base = M.pin.base } or nil,
    pinned  = M.pinned,
    hostRestart = M.hostRestart,
  }
  out.live, out.liveWhy = M.liveSet()
  if v then
    local yes, no, total, needed = M.tally()
    out.vote = { id = v.id, map = v.target.name, label = v.target.label, by = v.by,
      yes = yes, no = no, total = total, needed = needed, left = v.left,
      instant = M.isInstant(v.target) or nil }
  end
  if withList then
    local list, served = {}, M.served()
    for _, e in ipairs(M.catalog()) do
      list[#list + 1] = { name = e.name, label = e.label, zip = e.zip,
        where = e.where, current = e.current, default = e.default, custom = e.custom,
        instant = M.isInstant(e, served) or nil }
    end
    out.list = list
  end
  -- After the list, which re-reads the names.
  out.currentLabel = M.labelFor(current)
  return out
end

local function send(pid, withList, err)
  MP.TriggerClientEvent(pid, 'RM_Maps', Util.JsonEncode(snapshot(withList, err)))
end

local function broadcast()
  MP.TriggerClientEvent(-1, 'RM_Maps', Util.JsonEncode(snapshot(false)))
end

-- A refusal, to the one person who asked. A toast, because most drivers have
-- no chat app, and on the panel under the Map controls.
local function tell(pid, msg)
  MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({
    kind = 'session', msg = 'Map', sub = msg,
  }))
  send(pid, false, msg)
end

-- ---------------------------------------------------------------------------
-- The switch
-- ---------------------------------------------------------------------------
local function reset()
  M.state = { phase = 'idle' }
  if not M.vote then timerOff() end
end

local function fail(msg)
  print('[RaceManager] Map switch failed: ' .. msg)
  M.lastError = msg
  M.last = { ok = false, to = M.state.target and M.state.target.label, note = msg, at = os.time() }
  reset()
  broadcast()
end

local function pendingPath() return at(M.paths.data .. '/mapSwitch.json') end

local function kickEveryone()
  local label = M.state.target.label
  local reason = M.state.method == 'manual'
    and ('Race Manager: switching the map to ' .. label .. '. Rejoin once the server has been restarted.')
    or ('Race Manager: the server is restarting onto ' .. label .. '. Rejoin in about a minute.')
  if M.state.method == 'exit' and M.hosting().container then
    reason = reason .. ' If it stays down, start it from your hosting panel.'
  end
  for pid in pairs(MP.GetPlayers() or {}) do
    if MP.DropPlayer then pcall(MP.DropPlayer, pid, reason) end
  end
end

-- The map by name, if it can be switched to.
local function pick(name)
  local list, byName = M.catalog()
  local target = type(name) == 'string' and byName[name:lower()]
  if not target then return nil, 'No map called "' .. tostring(name) .. '" on this server.' end
  if target.current then return nil, target.label .. ' is already the map.' end
  return target, list
end

-- Start the countdown. Shared by an admin's switch and a vote that passed.
local function begin(name, by)
  if M.state.phase ~= 'idle' then return false, 'A map switch is already under way.' end
  local busy = host.busy()
  if busy then return false, 'Not while ' .. busy .. ': end it first.' end
  local target, list = pick(name)
  if not target then return false, list end
  local fromEntry
  for _, e in ipairs(list) do if e.current then fromEntry = e end end

  local instant = M.isInstant(target)
  if not instant and not M.restarts then return false, M.needsLoading(target) end
  if not instant and M.hosting().panel then
    -- A restart on a game panel needs the pin, and the pin needs MP.Set: the
    -- panel puts its own Map back at every start.
    local live, why = M.liveSet()
    if not live then
      return false, why == 'blocked'
        and ('Your host does not let plugins change the map. Set ' .. target.label
          .. ' as the Map in your hosting panel, then restart the server.')
        or ('Switching to a map in custom_maps on a game panel needs BeamMP-Server 3.6 or '
          .. 'newer. Or set the Map in your hosting panel.')
    end
  end
  local info, method, grace, note
  if instant then
    info, method, grace = {}, 'instant', 0
    note = 'No restart: everyone is disconnected and rejoins straight onto ' .. target.label .. '.'
  else
    info = M.probe()
    method, grace, note = M.resolveRestart(info)
  end
  local hold = M.restartHold(method)
  if hold > M.COUNTDOWN then
    note = (note and (note .. ' ') or '') .. 'Waiting until the server has run '
      .. M.RESTART_SPACING .. ' seconds: a game panel does not restart a server that '
      .. 'stopped again so soon.'
  end
  local left = math.max(M.COUNTDOWN, hold)
  M.lastError = nil
  M.state = {
    phase = 'countdown', left = left, target = target, fromEntry = fromEntry,
    from = host.getCurrentMap(), probe = info, method = method, grace = grace, note = note,
    by = by,
  }
  print(string.format('[RaceManager] Map switch to %s by %s: %s (parent %s, pid %s)',
    target.name, by, method, tostring(info.parent), tostring(info.pid)))
  if instant then
    MP.SendChatMessage(-1, string.format('[RaceManager] Switching the map to %s (%s). '
      .. 'Everyone is disconnected in %d seconds: rejoin straight away, no restart.',
      target.label, by, left))
    host.notifyField('session', 'Map change to ' .. target.label,
      'Everyone is disconnected in ' .. left .. ' seconds. Rejoin straight away.')
  else
    MP.SendChatMessage(-1, string.format('[RaceManager] Switching the map to %s (%s). '
      .. 'Everyone is disconnected in %d seconds and the server restarts.',
      target.label, by, left))
    host.notifyField('session', 'Map change to ' .. target.label,
      'The server restarts in ' .. left .. ' seconds. Rejoin in about a minute.')
  end
  timerOn()
  broadcast()
  return true
end

-- No restart: the map is already loaded. The setting first, then the kick, so
-- even the fastest rejoin lands on the new map. Nothing moves and the config is
-- not written (the Management Tool would restart on it): the pin keeps it.
function M.switchLive()
  local s = M.state
  local target = s.target
  local value = '/levels/' .. target.name .. '/info.json'
  pcall(MP.Set, MP.Settings.Map, value)
  if not same(host.getCurrentMap(), target.name) then
    -- Refused without a word: the host blocks MP.Set. Nobody was kicked.
    M.setBlocked = true
    return fail('The server did not take the new map: your host does not let plugins '
      .. 'change it. Set ' .. target.label .. ' as the Map in your hosting panel and restart.')
  end
  print(string.format('[RaceManager] Map switched to %s with no restart (%s)', value, tostring(s.by)))
  -- What belonged to the old map goes, as a restart would have dropped it.
  if host.mapChanged then
    local ok, err = pcall(host.mapChanged, 'map switched to ' .. target.label)
    if not ok then print('[RaceManager] Map switch: clearing the old track failed: ' .. tostring(err)) end
  end
  writePin(target)
  local reason = 'Race Manager: the map is now ' .. target.label .. '. Rejoin now.'
  for pid in pairs(MP.GetPlayers() or {}) do
    if MP.DropPlayer then pcall(MP.DropPlayer, pid, reason) end
  end
  M.lastError = nil
  M.last = { ok = true, to = target.label, instant = true, at = os.time() }
  reset()
  broadcast()
end

-- ---------------------------------------------------------------------------
-- The vote
-- ---------------------------------------------------------------------------
local function endVote(passed, why)
  local v = M.vote
  M.vote = nil
  print(string.format('[RaceManager] Map vote for %s %s: %s', v.target.name,
    passed and 'passed' or 'failed', why))
  if passed then
    local ok, err = begin(v.target.name, 'vote called by ' .. v.by)
    if not ok then
      host.notifyField('session', 'Map vote passed', 'But not switching: ' .. err)
    end
  else
    if not v.byAdmin then M.voteCooldownUntil = os.time() + M.VOTE_COOLDOWN end
    host.notifyField('session', 'Map vote failed', v.target.label .. ': ' .. why)
  end
  if M.state.phase == 'idle' then timerOff() end
  broadcast()
end

-- Settled as soon as it can be: a pass the moment enough have said yes, a
-- fail the moment the undecided could not carry it any more.
local function checkVote()
  local yes, no, total, needed = M.tally()
  if yes >= needed then
    return endVote(true, yes .. ' of ' .. total .. ' voted yes')
  end
  if yes + (total - yes - no) < needed then
    return endVote(false, yes .. ' of ' .. total .. ' voted yes, ' .. needed .. ' needed')
  end
  broadcast()
end

function M.voteStart(pid, raw)
  local admin = host.isAdmin(pid)
  if M.vote then return tell(pid, 'A map vote is already running.') end
  if M.state.phase ~= 'idle' then return tell(pid, 'A map switch is already under way.') end
  if not admin then
    if cfg('mapVoting', true) ~= true then
      return tell(pid, 'Map voting is locked by the race director.')
    end
    local wait = M.voteCooldownUntil - os.time()
    if wait > 0 then return tell(pid, 'Another map vote can be called in ' .. wait .. ' seconds.') end
  end
  local busy = host.busy()
  if busy then return tell(pid, 'Not while ' .. busy .. '.') end
  local ok, data = pcall(Util.JsonDecode, raw or '')
  local target, err = pick(ok and type(data) == 'table' and data.map)
  if not target then return tell(pid, err) end
  if not M.restarts and not M.isInstant(target) then return tell(pid, M.needsLoading(target)) end

  M.voteSeq = M.voteSeq + 1
  local by = MP.GetPlayerName(pid) or ('player ' .. pid)
  M.vote = { id = M.voteSeq, target = target, by = by, byAdmin = admin,
    yes = { [pid] = true }, no = {}, left = M.VOTE_SECONDS }
  print(string.format('[RaceManager] Map vote for %s called by %s', target.name, by))
  host.notifyField('session', 'Map vote: ' .. target.label,
    by .. ' wants to switch. Vote in Phoenix Race Manager (PRM).')
  timerOn()
  checkVote()
end

function M.castVote(pid, raw)
  local v = M.vote
  if not v then return end
  local ok, data = pcall(Util.JsonDecode, raw or '')
  local yes = ok and type(data) == 'table' and data.yes == true
  v.yes[pid] = yes or nil
  v.no[pid] = (not yes) or nil
  checkVote()
end

local function stopVote(why)
  local label = M.vote.target.label
  M.vote = nil
  if M.state.phase == 'idle' then timerOff() end
  print('[RaceManager] Map vote for ' .. label .. ' stopped: ' .. why)
  host.notifyField('session', 'Map vote stopped', label .. ': ' .. why)
  broadcast()
end

function M.voteCancel(pid)
  if not host.requireAuth(pid) then return end
  if not M.vote then return send(pid, false) end
  stopVote('stopped by the race director')
end

-- The lock and the pass mark. Written to config.json, so a lock set on race
-- night survives the restart a switch causes.
function M.voteConfig(pid, raw)
  if not host.requireAuth(pid) then return end
  local ok, data = pcall(Util.JsonDecode, raw or '')
  if not ok or type(data) ~= 'table' then return end
  if type(data.enabled) == 'boolean' then host.CFG.mapVoting = data.enabled end
  local pct = tonumber(data.percent)
  if pct then
    pct = math.floor(pct)
    if pct >= 1 and pct <= 100 then host.CFG.mapVotePercent = pct end
  end
  host.saveConfig()
  print(string.format('[RaceManager] Map voting %s, passes at %d%%',
    host.CFG.mapVoting and 'open' or 'locked', host.CFG.mapVotePercent))
  if M.vote and not host.CFG.mapVoting and not M.vote.byAdmin then
    return stopVote('voting was locked')
  end
  if M.vote then return checkVote() end
  broadcast()
end

function M.onPlayerDisconnect(pid)
  if not M.vote then return end
  M.vote.yes[pid], M.vote.no[pid] = nil, nil
end

-- ---------------------------------------------------------------------------
-- The clock
-- ---------------------------------------------------------------------------
function M.tick()
  if M.vote then
    M.vote.left = M.vote.left - 1
    if M.vote.left > 0 then return checkVote() end
    local yes, _, total, needed = M.tally()
    return endVote(yes >= needed, yes .. ' of ' .. total .. ' voted yes, '
      .. needed .. ' needed, time up')
  end
  local s = M.state
  if s.phase == 'countdown' then
    s.left = s.left - 1
    if s.left == 5 then
      host.notifyField('session', 'Map change to ' .. s.target.label,
        'Everyone is disconnected in 5 seconds')
    end
    if s.left > 0 then return broadcast() end
    if s.method == 'instant' then return M.switchLive() end
    s.phase, s.left = 'kicking', M.SETTLE
    kickEveryone()
  elseif s.phase == 'kicking' then
    s.left = s.left - 1
    if s.left > 0 then return end
    M.moveAndRestart()
  elseif s.phase == 'restarting' then
    s.left = s.left - 1
    if s.left > 0 then
      if M.renudge(s) then
        print('[RaceManager] Map switch: the config check has not restarted the server yet; '
          .. 'ServerConfig.toml respelt again')
      end
      return
    end
    print('[RaceManager] Map switch: nothing restarted the server in ' .. s.grace
      .. ' seconds; restarting it from here')
    if M.sys.exit and M.spawnRelauncher(s.probe) then
      return M.stopServer('map switch, relaunch after the wait')
    end
    s.phase = 'staged'
    timerOff()
    print('[RaceManager] Map switch staged: restart the server to load ' .. s.target.label)
  end
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------
-- The list is for everyone: a driver picks from it to call a vote. A joining
-- client asks for the state alone ({"list":false}), which reads no zips.
function M.request(pid, raw)
  local ok, data = pcall(Util.JsonDecode, raw ~= '' and raw or '{}')
  send(pid, not (ok and type(data) == 'table' and data.list == false))
end

-- Either tier: a display name is undone by renaming it back. An empty label
-- (or the default one) goes back to the default.
function M.rename(pid, raw)
  if not host.requireAuth(pid) then return end
  local ok, data = pcall(Util.JsonDecode, raw or '')
  if not ok or type(data) ~= 'table' or type(data.map) ~= 'string' then return end
  local _, byName = M.catalog()
  local e = byName[data.map:lower()]
  if not e then return tell(pid, 'No map called "' .. data.map .. '" on this server.') end
  if not M.namesOk then
    return tell(pid, 'mapNames.json in the Data folder does not parse. Fix it on the server first.')
  end
  local label = M.cleanLabel(data.label)
  if label == e.default then label = nil end
  M.names[e.name:lower()] = label and { name = e.name, label = label } or nil
  if not saveNames() then return tell(pid, 'Could not write mapNames.json.') end
  print(string.format('[RaceManager] Map %s is now shown as "%s" (%s)', e.name,
    label or e.default, MP.GetPlayerName(pid) or pid))
  -- Everyone's list: the name shows in their vote menu and in a switch too.
  MP.TriggerClientEvent(-1, 'RM_Maps', Util.JsonEncode(snapshot(true)))
end

-- An admin switches at will, and that includes over a vote in progress.
function M.switch(pid, raw)
  if not host.requireAuth(pid) then return end
  local ok, data = pcall(Util.JsonDecode, raw or '')
  local name = ok and type(data) == 'table' and data.map
  if type(name) ~= 'string' or name == '' then return end
  local target, err = pick(name)
  if not target then return tell(pid, err) end
  if M.state.phase ~= 'idle' then return tell(pid, 'A map switch is already under way.') end
  local busy = host.busy()
  if busy then return tell(pid, 'Not while ' .. busy .. ': end it first.') end
  if M.vote then stopVote('the race director switched the map') end
  local by = MP.GetPlayerName(pid) or ('player ' .. pid)
  local started
  started, err = begin(name, by)
  if not started then tell(pid, err) end
end

function M.cancel(pid)
  if not host.requireAuth(pid) then return end
  if M.state.phase ~= 'countdown' then return send(pid, false) end
  local label = M.state.target.label
  reset()
  print('[RaceManager] Map switch to ' .. label .. ' cancelled')
  host.notifyField('session', 'Map change cancelled', 'Staying on this map')
  broadcast()
end

-- Joining while the old server is still up but its map zip has moved would
-- fail the download or land on a map about to disappear.
function M.onPlayerAuth()
  local p = M.state.phase
  if p == 'kicking' or p == 'restarting' then
    return 'The server is switching maps. Try again in a minute.'
  end
end

-- The pin at a start (see the top): set the chosen map again if the panel put
-- its own back, follow the setting if somebody changed it since.
local function applyPin(b)
  local pin = readJson(dataPath('mapPin.json'))
  if not pin or type(pin.to) ~= 'string' then return end
  if same(b.map, pin.to) then return M.clearPin() end   -- the config holds it now
  if not same(b.map, pin.base) then
    print('[RaceManager] The Map setting is ' .. tostring(b.map) .. ' now, not '
      .. tostring(pin.base) .. ': following it rather than ' .. pin.to .. ', chosen in game')
    return M.clearPin()
  end
  local _, byName = M.catalog()
  local e = byName[pin.to:lower()]
  if not (e and M.isInstant(e)) then
    local live, why = M.liveSet()
    local note = (not live and why == 'blocked')
      and ('Your host does not let plugins change the map: set ' .. (pin.label or pin.to)
        .. ' as the Map in your hosting panel.')
      or ((pin.label or pin.to) .. ' is not in Resources/Client any more, so the server '
        .. 'stays on ' .. tostring(b.map) .. '.')
    M.clearPin()
    M.last = { ok = false, to = pin.label or pin.to, at = os.time(), note = note }
    print('[RaceManager] Map chosen in game not kept: ' .. note)
    return
  end
  pcall(MP.Set, MP.Settings.Map, '/levels/' .. e.name .. '/info.json')
  if not same(host.getCurrentMap(), e.name) then
    M.setBlocked = true
    M.clearPin()
    M.last = { ok = false, to = e.label, at = os.time(),
      note = 'Your host does not let plugins change the map: set ' .. e.label
        .. ' as the Map in your hosting panel.' }
    print('[RaceManager] Map chosen in game not kept: MP.Set was refused')
    return
  end
  M.pin = pin
  M.pinned = { to = e.label, base = b.map }
  print(string.format('[RaceManager] Kept %s, chosen in game. The Map setting (your hosting '
    .. "panel's) still says %s: set it there to make the choice permanent.", e.label, tostring(b.map)))
end

-- After a restart: did the switch take, and did the host start the server again?
-- The records are marked read and the relaunch helper is left, not deleted:
-- BeamMP watches every file the plugin folder held at its start and warns
-- about each one that goes.
function M.warm()
  -- Once per process: a hot reload runs onInit, and this, again.
  if not M.warmed then
    M.warmed = true
    local b = boot()
    local stop = readJson(dataPath('lastStop.json'))
    if stop and not stop.read then
      stop.read = true
      writeJson(dataPath('lastStop.json'), stop)
      local secs = tonumber(stop.at) and (b.at - stop.at) or nil
      if secs and secs >= 0 then
        M.hostRestart = { secs = secs, auto = secs <= M.SLOW_RESTART, at = b.at }
        writeJson(dataPath('hostRestart.json'), M.hostRestart)
        print(string.format('[RaceManager] The server was down %d seconds after stopping itself%s',
          secs, M.hostRestart.auto and '' or ': its host did not start it again by itself'))
      end
    else
      M.hostRestart = readJson(dataPath('hostRestart.json'))
    end
    applyPin(b)
  end
  local rec = readJson(pendingPath())
  if not rec or rec.read then return end
  rec.read = true
  writeJson(pendingPath(), rec)
  if type(rec.to) ~= 'string' then return end
  local now = host.getCurrentMap()
  local took = same(now, rec.to)
  local secs = tonumber(rec.at) and (os.time() - rec.at) or nil
  M.last = {
    ok = took, to = rec.label or rec.to, at = rec.at, secs = secs,
    note = not took and ('The server came back on ' .. tostring(now) .. ', not ' .. rec.to) or nil,
  }
  if took and secs and secs > M.SLOW_RESTART then
    M.last.note = 'The server was down ' .. math.floor(secs / 60) .. ' min: your host did not '
      .. 'start it again by itself. After a switch to a map in custom_maps, start it from your '
      .. 'hosting panel, or keep the maps you use in Resources/Client so they switch with no restart.'
  end
  if took then
    print(string.format('[RaceManager] Map switch to %s complete%s', rec.to,
      secs and (' (' .. secs .. ' s)') or ''))
  else
    print('[RaceManager] Map switch did not take: ' .. M.last.note)
  end
end

-- The RM_Map* globals, installed here and not at file scope: see the top.
function M.init(h)
  host = h
  M.host = h   -- for tests: CFG and busy() are locals of main.lua
  function RM_onMapRequest(pid, raw) M.request(pid, raw) end
  function RM_onMapSwitch(pid, raw) M.switch(pid, raw) end
  function RM_onMapCancel(pid) M.cancel(pid) end
  function RM_onMapVoteStart(pid, raw) M.voteStart(pid, raw) end
  function RM_onMapVote(pid, raw) M.castVote(pid, raw) end
  function RM_onMapVoteCancel(pid) M.voteCancel(pid) end
  function RM_onMapVoteConfig(pid, raw) M.voteConfig(pid, raw) end
  function RM_onMapRename(pid, raw) M.rename(pid, raw) end
  function RM_MapTick() M.tick() end
  function RM_Map_onPlayerAuth() return M.onPlayerAuth() end
  function RM_Map_onPlayerDisconnect(pid) M.onPlayerDisconnect(pid) end
end

-- The half that starts processes, when this install has it.
local haveTools, tools = pcall(require, 'hosttools')
if haveTools and type(tools) == 'table' and tools.maps then
  tools.maps(M, {
    at = at, readFile = readFile, exists = exists, pause = pause, rename = rename, move = move,
    clientDir = clientDir, storeDir = storeDir, dataPath = dataPath, writeJson = writeJson,
    boot = boot, cfg = cfg, fail = fail, timerOff = timerOff, writePin = writePin,
    pendingPath = pendingPath,
  })
end

return M
