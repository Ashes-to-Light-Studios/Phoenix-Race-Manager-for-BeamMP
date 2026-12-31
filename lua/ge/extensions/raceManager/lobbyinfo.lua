-- PhoenixRM: THE LOBBY'S WORDS. The rules in force and an event's results, as rows of
-- text for the lobby page. Every function here reads what the server sent (RM_Update,
-- RM_DerbyUpdate) and changes nothing; lobby.lua decides what is shown when.

local I = {}

local function num(v) return tonumber(v) or 0 end

-- %g: a whole number off the wire is a float, and "5.0 laps" is not a rule.
local function count(n, word)
  return string.format('%g %s%s', n, word, n == 1 and '' or 's')
end

-- A length set in seconds: "10 min", "1:30" or "45s".
local function span(s)
  s = math.floor(num(s) + 0.5)
  if s < 60 then return s .. 's' end
  if s % 60 == 0 then return math.floor(s / 60) .. ' min' end
  return string.format('%d:%02d', math.floor(s / 60), s % 60)
end

local function secs(v) return string.format('%gs', num(v)) end

-- The board's own form. To the millisecond first, or 59.9996 reads 0:60.000.
local function lap(t)
  local ms = math.floor(num(t) * 1000 + 0.5)
  return string.format('%d:%02d.%03d', math.floor(ms / 60000), math.floor(ms / 1000) % 60, ms % 1000)
end

local function clock(t)
  t = math.floor(num(t))
  return string.format('%d:%02d', math.floor(t / 60), t % 60)
end

local function list(v) return type(v) == 'table' and v or {} end

function I.nameOf(d)
  return type(d.alias) == 'string' and d.alias ~= '' and d.alias or tostring(d.name or '?')
end

-- ---------------------------------------------------------------------------
-- The rules
-- ---------------------------------------------------------------------------
local GRIDS = {
  quali = 'Fastest qualifier first', reverse = 'Slowest qualifier first', random = 'Random',
  heats = 'By the heat results', points = 'Most cup points first',
  pointsrev = 'Fewest cup points first', custom = 'Set by race control',
}

local function distance(d)
  if d.pointToPoint then return 'Point to point, driven once' end
  local mins = math.floor(num(d.raceTimeLimit) / 60 + 0.5)
  if d.raceMode == 'timed' then return mins .. ' min + 1 lap' end
  local laps = count(num(d.totalLaps), 'lap')
  if d.raceMode == 'endurance' then return laps .. ' or ' .. mins .. ' min, whichever is first' end
  return laps
end

local function quali(d)
  local laps, time = num(d.qualiLapLimit), num(d.qualiTimeLimit)
  if laps > 0 and time > 0 then return count(laps, 'timed lap') .. ', within ' .. span(time) end
  if laps > 0 then return count(laps, 'timed lap') end
  if time > 0 then return span(time) end
  return 'No limit'
end

local function start(d, stalls)
  local text
  if d.paceLap and not d.pointToPoint then
    text = 'A pace lap, then the green'
  elseif d.freeStart then
    text = 'Lights, cars not held. Jump start: '
      .. (d.jumpStartPenalty == 'joker' and 'a second joker lap' or '+' .. secs(d.jumpStartSeconds))
  else
    text = 'Lights, cars held until GO'
  end
  return d.raceFromPits and stalls > 0 and text .. ', from the pit stalls' or text
end

local function resets(d)
  local max = num(d.maxResets)
  if max == 0 then return 'None' end
  local text = (max < 0 and 'Unlimited' or string.format('%g each', max))
    .. (d.resetMode == 'checkpoint' and ', at the last checkpoint' or ', on the spot')
  local rule = list(d.resetRule)
  return rule.enabled and text .. '. Each costs ' .. secs(rule.seconds) or text
end

-- A skipped checkpoint's penalty, which leaving the track earns too.
local function penalty(cp, warnings)
  local time, lift = '+' .. secs(cp.penaltySec), 'lift off for ' .. secs(cp.liftSec)
  local text = cp.type == 'lift' and lift or cp.type == 'liftAndTime' and time .. ' and ' .. lift or time
  text = text:sub(1, 1):upper() .. text:sub(2)
  return num(warnings) > 0 and text .. ' after ' .. count(num(warnings), 'warning') or text
end

-- Only what is on: a rule that is off is not a rule. Empty until the server has said.
function I.raceRules(d)
  local rows = {}
  if d.phase == nil then return rows end
  local function add(label, value) rows[#rows + 1] = { label = label, value = value } end
  local cp, stops, wear = list(d.cpSkip), list(d.pitStopRule), list(d.tireWear)
  local limits, stalls = list(d.trackLimits), num(cp.pitStalls)

  add('Race', distance(d))
  if num(d.heatCount) > 0 then
    add('Heats', count(num(d.heatCount), 'heat')
      .. (num(d.heatLaps) > 0 and ' of ' .. count(num(d.heatLaps), 'lap') or '')
      .. (num(d.heatTransfer) > 0 and string.format(', first %g go through', num(d.heatTransfer)) or ''))
  end
  add('Qualifying', quali(d))
  add('Grid', GRIDS[d.gridMode] or GRIDS.quali)
  add('Start', start(d, stalls))
  add('Finish', num(d.finishTimer) > 0
    and 'Closes ' .. span(d.finishTimer) .. ' after '
      .. (num(d.finishAfter) > 1 and count(num(d.finishAfter), 'car') .. ' are home' or 'the first car')
    or 'Waits for every car')
  add('Resets', resets(d))
  if d.jokerEnabled and num(d.jokerGates) > 0 then
    add('Joker lap', 'Take it once. A second run ' .. (d.jokerExtra == 'dsq' and 'disqualifies you'
      or 'costs ' .. secs(d.jokerExtraSeconds)))
  end
  if num(stops.required) > 0 and stalls > 0 then
    add('Pit stops', count(num(stops.required), 'stop') .. ' to make. '
      .. (stops.missed == 'time' and 'Each one missed: +' .. secs(stops.seconds) or 'Miss one: disqualified'))
  end
  if cp.enabled then add('Skipping a checkpoint', penalty(cp, cp.warnings)) end
  if limits.enabled then add('Leaving the track', penalty(cp, limits.warnings)) end
  if wear.on or wear.warmup then
    add('Tires', wear.on and wear.warmup and 'They wear, and grip less when cold'
      or wear.on and 'They wear and lose grip' or 'They grip less when cold')
  end
  if d.drafting then add('Drafting', 'On') end
  return rows
end

-- An arena somebody has set up: loaded by name, or drawn and not saved.
function I.hasArena(d)
  return d ~= nil and (#list(d.boundary) >= 3 or #list(d.startPositions) > 0
    or type(d.arena) == 'string' and d.arena ~= '')
end

function I.derbyRules(d)
  local rows = {}
  if not I.hasArena(d) then return rows end
  local dm = d.derbyMode == 'dm'
  local function add(label, value) rows[#rows + 1] = { label = label, value = value } end
  if type(d.arena) == 'string' and d.arena ~= '' then add('Arena', d.arena) end
  add('Derby', dm and 'Deathmatch, ' .. (num(d.lives) == 1 and '1 life' or string.format('%g lives', num(d.lives)))
    or 'Last man standing, one life')
  -- Only a stop spends a life: out of bounds is out in both.
  add('Stopped', secs(d.demoLimit) .. (dm and ' and you lose a life' or ' and you are out'))
  if #list(d.boundary) >= 3 then add('Out of bounds', secs(d.oobLimit) .. ' and you are out') end
  if num(d.maxResets) >= 0 then
    add('Resets', num(d.maxResets) == 0 and 'None' or string.format('%g each', num(d.maxResets)))
  end
  return rows
end

-- ---------------------------------------------------------------------------
-- The results: { title, rows = { pos, name, number, value, note, me } }, or nil when
-- nobody took part.
-- ---------------------------------------------------------------------------
local OUT = { dnf = 'DNF', dsq = 'DSQ' }

local function result(title, rows, note)
  return #rows > 0 and { title = title, rows = rows, note = note } or nil
end

local function row(d, me, pos, value, note)
  return { pos = pos, name = I.nameOf(d), number = d.number, value = value, note = note,
    me = me or nil }
end

local function isMe(data, d) return data.myPid ~= nil and tonumber(d.id) == tonumber(data.myPid) end

function I.raceResult(data)
  local rows, best = {}, nil
  for _, d in ipairs(list(data.drivers)) do
    if type(d) == 'table' then
      if d.status == 'finished' then
        local down = num(d.down)
        rows[#rows + 1] = row(d, isMe(data, d), d.position,
          down > 0 and '+' .. count(down, 'lap') or lap(d.finishTime))
      elseif OUT[d.status] then
        -- "DNF - Disconnected": the first half is the value beside it.
        local note = type(d.outReason) == 'string' and (d.outReason:gsub('^.- %- ', '')) or nil
        -- The place held when it stopped, as the results file has it.
        if d.status == 'dnf' and num(d.heldPos) > 0 then
          note = (note and note .. ' ' or '') .. string.format('(was P%d)', num(d.heldPos))
        end
        rows[#rows + 1] = row(d, isMe(data, d), nil, OUT[d.status], note)
      end
      if data.bestLapPid ~= nil and tonumber(d.id) == tonumber(data.bestLapPid)
          and tonumber(data.bestLapTime) then
        best = 'Fastest lap: ' .. I.nameOf(d) .. ', ' .. lap(data.bestLapTime)
      end
    end
  end
  local out = result('Race result', rows, best)
  -- Race control may still change it (review.lua on the server).
  if out and type(data.review) == 'table' and data.review.state == 'provisional' then out.provisional = true end
  return out
end

-- Fastest first, as the server lists them between sessions.
function I.qualiResult(data)
  local rows = {}
  for _, d in ipairs(list(data.drivers)) do
    if type(d) == 'table' and tonumber(d.qualiBest) then
      rows[#rows + 1] = row(d, isMe(data, d), #rows + 1, lap(d.qualiBest))
    end
  end
  return result('Qualifying result', rows)
end

-- In the derby's own order. `you` marks this driver (derby.lua).
function I.derbyResult(d)
  local rows = {}
  for i, p in ipairs(list(d.players)) do
    if type(p) == 'table' then
      local value = p.elimTime and clock(p.elimTime) or nil
      if d.byPoints then value = string.format('%g pts', num(list(p.hit).p)) end
      local note = p.status == 'winner' and 'Winner' or p.status == 'alive' and 'Survived'
        or p.takenBy and 'Taken out by ' .. tostring(p.takenBy) or p.reason or 'Eliminated'
      rows[#rows + 1] = row(p, p.you == true, i, value, note)
    end
  end
  return result('Derby result', rows)
end

return I
