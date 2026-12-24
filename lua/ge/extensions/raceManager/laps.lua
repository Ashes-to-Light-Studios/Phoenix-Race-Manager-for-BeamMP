-- PhoenixRM: LAP HISTORY, the client half.
--
-- The laps are the server's (server/RaceManager/laps.lua). This only carries
-- the open Laps panel's requests up and the answers down.

local D = {}
local host

function D.init(h)
  host = h
end

-- The session the panel shows (0: the newest), how many of its laps it holds,
-- and the count it was last given: the server sends the rest, or nothing.
function D.lapsRequest(id, have, rev)
  if not host.inMultiplayer() then return end
  TriggerServerEvent('RM_LapsRequest', jsonEncode({
    id = tonumber(id) or 0, have = tonumber(have) or 0, rev = tonumber(rev) or 0 }))
end

function D.onLaps(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  guihooks.trigger('RaceManagerLaps', data)
end

return D
