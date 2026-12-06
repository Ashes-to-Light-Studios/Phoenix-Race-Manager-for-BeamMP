-- Race Manager: LAP RECORDS, the client half.
--
-- The boards live on the server (server/RaceManager/records.lua), which scores
-- them at the end of each session and owns the files. This file only carries
-- the panel's requests up and the answer down, and each practice lap on a
-- saved circuit up for the practice boards.
--
-- `kind` 'practice' names the practice boards; anything else the sessions'.

local D = {}
local host

function D.init(h)
  host = h
end

local function withKind(data, kind)
  if kind == 'practice' then data.kind = 'practice' end
  return data
end

-- Anyone may look. layout nil asks for the loaded layout's board.
function D.recordsRequest(layout, kind)
  if not host.inMultiplayer() then return end
  local data = {}
  if type(layout) == 'string' and layout ~= '' then data.layout = layout end
  TriggerServerEvent('RM_RecordsRequest', jsonEncode(withKind(data, kind)))
end

-- Admin tier only; the server checks.
function D.recordsClear(layout, kind)
  if type(layout) ~= 'string' or layout == '' or not host.inMultiplayer() then return end
  TriggerServerEvent('RM_RecordsClear', jsonEncode(withKind({ layout = layout }, kind)))
end

function D.recordsRemove(layout, driver, kind)
  if type(layout) ~= 'string' or layout == '' or type(driver) ~= 'string'
      or driver == '' or not host.inMultiplayer() then return end
  TriggerServerEvent('RM_RecordsRemove', jsonEncode(withKind({ layout = layout, driver = driver }, kind)))
end

-- A practice lap, at the line. The caller checks the track is the saved copy.
function D.recordsPracticeLap(layout, lapTime)
  local t = tonumber(lapTime)
  if type(layout) ~= 'string' or layout == '' or not t or t <= 0
      or not host.inMultiplayer() then return end
  TriggerServerEvent('RM_PracticeLap', jsonEncode({ layout = layout, lapTime = t }))
end

function D.onRecords(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  guihooks.trigger('RaceManagerRecords', data)
end

return D
