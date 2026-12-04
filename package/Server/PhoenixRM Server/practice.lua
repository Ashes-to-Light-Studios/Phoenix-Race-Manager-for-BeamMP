-- Race Manager: AUTO PRACTICE, lap timing between sessions on the loaded track.
--
-- Free practice (main.lua, RM_onLoadLayout forPractice) is something a driver
-- starts. This starts it for them: while the server is idle on a circuit,
-- every client is told to time itself on that track, from the line, solid and
-- without the pit stalls (the client's practice.auto). Each driver still picks
-- any track open for practice with Start Practice; the layouts on one map
-- never compete, because practice tracks are per client.
--
-- TOLD ON A CHANGE, NOT EVERY PUSH: when the answer to "which circuit" moves
-- (a session ends or starts, a track loads, the switch flips), and once to a
-- client that has just been sent the track (RM_RequestState). A driver who
-- ends it stays out until the next change.
--
-- THE LOADED TRACK OVER A RESTART. The public layout is kept per map in
-- Data/practice.json and loaded again at boot and on a map switch while auto
-- practice is on: with no track after a restart there is nothing to time.
--
-- NOTHING GLOBAL AT FILE SCOPE, as rules.lua: RM_onSetAutoPractice comes from
-- init().

local M = {}
local host, race

M.on = true          -- the admin's switch, on unless Data/practice.json says off
M.broken = nil       -- why Data/practice.json could not be read, or nil

local loaded = {}    -- [map] = name of the public layout last loaded there
local told = false   -- what every client was last told: a layout name or false
local warmed = false -- the file has been read: until then nothing is written

local function practiceFile() return host.DATA_DIR .. '/practice.json' end

local function save()
  if not warmed or M.broken then return false end
  if host.ensureDir then host.ensureDir() end
  local ok, err = host.writeFile(practiceFile(),
    host.jsonStringify({ version = 1, auto = M.on, loaded = loaded }))
  if not ok then
    print('[RaceManager] Auto practice: could not write ' .. practiceFile() .. ': ' .. tostring(err))
  end
  return ok ~= nil
end

-- The circuit every client should be timing on now, or nil. A sprint or a drag
-- strip has no line to lap, so it gets none.
function M.target()
  if not M.on then return nil end
  local l = race.layout
  if type(l) ~= 'table' or type(l.name) ~= 'string' then return nil end
  if race.pointToPoint then return nil end
  if not host.idle() then return nil end
  return l.name
end

local function send(target, name)
  MP.TriggerClientEvent(target, 'RM_Practice', Util.JsonEncode(name
    and { on = true, auto = true, layout = name }
    or { on = false, auto = true }))
end

-- Every state push: tell every client when the answer moves. After RM_Update,
-- so the client already holds the phase it is checked against.
function M.sync()
  local want = M.target() or false
  if want == told then return end
  told = want
  send(-1, want or nil)
end

-- A client that was just sent the track.
function M.offer(pid)
  local want = M.target()
  if want then send(pid, want) end
end

-- The public layout on this map moved: a name, or nil when the track was
-- cleared or deleted. A map switch keeps the old map's entry.
function M.remember(name)
  local map = host.currentMap()
  if type(map) ~= 'string' or map == '' then return end
  if loaded[map] == name then return end
  loaded[map] = name
  save()
end

-- Boot and a map switch: the track this map was last on, while the switch is on.
function M.restore()
  if not M.on then return end
  local map = host.currentMap()
  local name = loaded[map]
  if not name then return end
  local l = host.findLayout(name)
  if not l then
    print(string.format('[RaceManager] Auto practice: "%s" is no longer saved for %s, so no track was loaded',
      name, tostring(map)))
    loaded[map] = nil
    save()
    return
  end
  host.loadPublic(l)
  print(string.format('[RaceManager] Auto practice: loaded "%s" again, the track %s was last on',
    l.name, tostring(map)))
end

-- Either tier, as opening a track for practice.
function M.set(pid, raw)
  local data = host.adminPayload(pid, raw)
  if not data then return end
  local on = data.on == true
  if on == M.on then return end
  M.on = on
  local kept = save()
  local who = tostring(MP.GetPlayerName(pid) or pid)
  local msg = on
    and '[RaceManager] Auto practice ON: between sessions every driver is timed on the loaded track.'
    or '[RaceManager] Auto practice off: drivers are timed between sessions only after Start Practice.'
  MP.SendChatMessage(-1, msg)
  print(msg .. ' (by ' .. who .. ')' .. (kept and '' or ', not kept over a restart'))
  host.broadcast()
end

-- Boot: the switch and the tracks, then this map's track back.
function M.warm()
  loaded, M.broken, warmed, M.on = {}, nil, false, true
  local f = io.open(practiceFile(), 'r')
  if f then
    local text = f:read('*a')
    f:close()
    local ok, data = pcall(host.jsonParse, text)
    if not ok or type(data) ~= 'table' then
      M.broken = 'Data/practice.json does not parse, so auto practice runs on its defaults '
        .. 'and nothing is kept until it is fixed or removed on the server.'
      print('[RaceManager] ' .. M.broken)
    else
      if type(data.auto) == 'boolean' then M.on = data.auto end
      if type(data.loaded) == 'table' then
        for map, name in pairs(data.loaded) do
          if type(map) == 'string' and type(name) == 'string' and name ~= '' then
            loaded[map] = name
          end
        end
      end
    end
  end
  warmed = true
  M.restore()
end

-- The RM_onSetAutoPractice global, installed here and not at file scope.
function M.init(h)
  host, race = h, h.race
  function RM_onSetAutoPractice(pid, raw) M.set(pid, raw) end
end

return M
