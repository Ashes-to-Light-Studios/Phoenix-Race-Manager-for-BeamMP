-- Race Manager: CONTACTS LOG, game side (a test build; the server half is
-- server/RaceManager/contacts.lua).
--
-- While the server's log is on, this game reports when ITS OWN car starts
-- touching another player's car: { other = that car's BeamMP id, dmg = our
-- car's damage figure }. The game's map keeps, for every car, the objects its
-- physics is colliding with (map.objects[id].objectCollisions) and its damage;
-- this reads both ten times a second and nothing else. A rub that goes on is
-- one contact: the same car counts again only after QUIET seconds apart.
--
-- If this game cannot tell (no map data, or no collision list on it), it says
-- so once, which is an answer the test needs too.

local M = {}

local EVERY = 0.1   -- seconds between looks
local QUIET = 2     -- seconds apart before the same car is a new contact

local on = false
local clock, acc = 0, 0
local seen = {}       -- other car's game id -> last clock it was touching ours
local told = false    -- "unsupported" sent this run

local host = {}

function M.init(h) host = h end

-- RM_ContactLog from the server: 'on' or 'off'.
function M.onLog(raw)
  on = raw == 'on'
  seen, told, acc = {}, false, 0
end

local function send(payload)
  if host.inMultiplayer and host.inMultiplayer() and TriggerServerEvent then
    TriggerServerEvent('RM_Contact', jsonEncode(payload))
  end
end

local function unsupported(why)
  if told then return end
  told = true
  send({ unsupported = why })
end

-- The BeamMP id ("<player>-<vehicle>") of another player's car, or nil for
-- anything else (a prop, a traffic car, our own).
local function serverId(gameId)
  if not (MPVehicleGE and type(MPVehicleGE.getServerVehicleID) == 'function') then return nil end
  local ok, sid = pcall(MPVehicleGE.getServerVehicleID, gameId)
  if not ok or type(sid) ~= 'string' or not sid:match('^%d+%-%d+$') then return nil end
  if type(MPVehicleGE.isOwn) == 'function' then
    local okOwn, own = pcall(MPVehicleGE.isOwn, gameId)
    if okOwn and own then return nil end
  end
  return sid
end

function M.update(dt)
  if not on then return end
  clock = clock + dt
  acc = acc + dt
  if acc < EVERY then return end
  acc = 0
  local veh = be and be:getPlayerVehicle(0)
  if not veh then return end
  if not (map and type(map.objects) == 'table') then return unsupported('no map data in this game') end
  local mine = map.objects[veh:getID()]
  if not mine then return end
  local cols = mine.objectCollisions
  if cols == nil then return unsupported('this game build lists no collisions on its map data') end
  if type(cols) ~= 'table' then return end
  for otherId in pairs(cols) do
    local last = seen[otherId]
    if not last or clock - last > QUIET then
      local sid = serverId(otherId)
      if sid then send({ other = sid, dmg = tonumber(mine.damage) or 0 }) end
    end
    seen[otherId] = clock
  end
end

return M
