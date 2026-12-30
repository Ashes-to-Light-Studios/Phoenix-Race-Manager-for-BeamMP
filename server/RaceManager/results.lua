-- PhoenixRM: RESULTS: the classification, the results file and where it goes.
--
-- One .txt per session, built when it ends and sent where the Admin panel's
-- Save results row says (CFG.saveResultsOnServer, copyResultsToAdmins): the
-- server's results folder, each logged-in admin's PC, both or neither. Both are
-- off as shipped. The text is built either way, for Discord. derby.lua and
-- drag.lua build their own and are handed save.
--
-- NOTHING GLOBAL AT FILE SCOPE. "results" sorts after "main", so BeamMP runs
-- this file on its own after main.lua has loaded it, and a file-scope handler
-- would replace the initialised one. The handlers come from init().

local M = {}

-- main.lua's, from init(). `cup`, `penalties` and `config` are those files.
local race, players, progress, lapFirsts, authenticatedPlayers, CFG
local auth, config, cup, penalties
local adminPayload, aliasOf, broadcastState, displayName, fmtLap, listDirectory
local makeDirectory, raceDistance, raceLengthLabel, raceOrderLess, removeFile

-- ---------------------------------------------------------------------------
-- Who finished where, and the awards
-- ---------------------------------------------------------------------------
-- Qualifying classification: the locked grid if any, else best lap. Kept
-- independent of the race, so pole and winner stay distinct.
function M.qualiClassification()
  local list = {}
  for _, rec in pairs(players) do
    -- On no board (race.unlisted), so not here either, unless they set a time.
    if rec.gridPos or rec.qualiBest or not race.unlisted(rec) then
      list[#list + 1] = rec
    end
  end
  table.sort(list, function (a, b)
    if a.gridPos and b.gridPos then return a.gridPos < b.gridPos end
    if (a.gridPos ~= nil) ~= (b.gridPos ~= nil) then return a.gridPos ~= nil end
    local ta, tb = a.qualiBest, b.qualiBest
    if ta and tb then
      if ta ~= tb then return ta < tb end
    elseif ta ~= tb then
      return ta ~= nil
    end
    return a.id < b.id
  end)
  return list
end

-- Did this driver take part? `players` is everyone CONNECTED (a heat leaves
-- most of the server out). A grid slot is the rule; the other tests guard it,
-- because dropping a driver who raced is worse than listing one who did not.
function M.tookPart(rec)
  if rec == nil then return false end
  return rec.gridPos ~= nil
    or rec.finishTime ~= nil
    or (rec.currentLap or 0) > 0
    or rec.status == 'dnf' or rec.status == 'dsq'
end

-- Race classification (raceOrderLess), PARTICIPANTS ONLY: the results file,
-- awards, cup round and heat transfer all read this, and a driver waiting for
-- their heat was being banked cup points. The live board (buildDrivers) still
-- shows everybody.
function M.raceClassification()
  local list = {}
  for _, rec in pairs(players) do
    if M.tookPart(rec) then list[#list + 1] = rec end
  end
  table.sort(list, raceOrderLess)
  return list
end

-- Fastest lap, half-distance leader, and the hard charger, for the results file
-- and the cup's bonuses alike (one rule). Pure; `final` saves a second sort.
function M.sessionAwards(final)
  final = final or M.raceClassification()
  local awards = {
    -- Tracked incrementally (RM_onLap).
    fastestLapPid = race.bestLapPid,
    fastestLapTime = race.bestLapTime,
  }

  -- Half-distance leader: first to complete lap ceil(n/2) (lapFirsts). None in
  -- a one-lap race.
  awards.halfWayLap = math.ceil(race.totalLaps / 2)
  -- lapFirsts is keyed by crossing: behind the pace car the formation lap is the
  -- first, so racing lap n is crossing n + 1.
  local pace = race.racePaceLapRun and 1 or 0
  awards.halfWayPid = (race.totalLaps >= 2) and lapFirsts[awards.halfWayLap + pace] or nil

  -- Hard charger: most places gained from grid to finish, classified finishers
  -- only, gain above zero; ties to the higher finisher.
  for i, rec in ipairs(final) do
    local classified = rec.finishTime ~= nil and rec.status ~= 'dsq'
    local start = rec.gridPos
    if classified and start then
      local gain = start - i
      if gain > 0 and (awards.hardChargerGain == nil or gain > awards.hardChargerGain) then
        awards.hardChargerPid  = rec.id
        awards.hardChargerGain = gain
        awards.hardChargerFrom = start
        awards.hardChargerTo   = i
      end
    end
  end
  return awards
end

-- ---------------------------------------------------------------------------
-- The results text
-- ---------------------------------------------------------------------------
-- Results are a SNAPSHOT under the name raced, so an alias also carries the
-- real BeamMP name: the only thread back to the session. Not when they are the
-- same name (a logged-in player named for their account).
function M.aliasNote(rec)
  local alias = aliasOf(rec)
  if not alias or alias:lower() == tostring(rec.name):lower() then return '' end
  return '  [' .. rec.name .. ']'
end

-- The text, and the same without its laps when it has them (laps.lua).
local function buildResultsText(cupRound, banked)
  local quali = M.qualiClassification()
  local final = M.raceClassification()
  local lines = {}
  local function add(s) lines[#lines + 1] = s end

  -- Laps run per driver: laps completed, less the pace lap (a crossing, not a
  -- lap). A car classified where it stood ran the laps it had completed.
  local pace = race.racePaceLapRun and 1 or 0
  local function lapsRun(rec)
    local n = progress.lapsDone(rec) - pace
    return n > 0 and n or 0
  end
  local leaderLaps = 0
  for _, rec in ipairs(final) do
    local n = lapsRun(rec)
    if n > leaderLaps then leaderLaps = n end
  end
  -- A classified car's Race Time cell: its time, or the laps it was down on
  -- the winner (a car home a lap down did not race the winner's distance).
  -- Every time penalty is IN the time shown, and said beside it as one total.
  local function finishCell(rec)
    local note = penalties.note(rec)
    note = note ~= '' and (' ' .. note) or ''
    local down = leaderLaps - lapsRun(rec)
    if down > 0 then return '+' .. down .. (down == 1 and ' lap' or ' laps') .. note end
    return fmtLap(progress.flagTime(rec)) .. note
  end
  -- Checkpoint skips and track limits, in one column while either rule was on:
  -- skips, times off the track, warnings, penalty seconds, lifts served and
  -- converted, and cut laps. And the Race Time column widened when any time
  -- carries a penalty note.
  local skipsOn = race.enableCheckpointSkipPenalty == true
  local limitsOn = race.trackLimits == true
  local timeW = 10
  for _, rec in ipairs(final) do
    if (rec.penaltySeconds or 0) > 0 or (rec.pitStopPenalty or 0) > 0 then timeW = 24 break end
  end
  for _, rec in ipairs(final) do
    if (rec.penaltySeconds or 0) > 0 and (rec.pitStopPenalty or 0) > 0 then timeW = 38 break end
  end
  local function skipCell(rec)
    local parts = {}
    if (rec.checkpointSkips or 0) > 0 then
      parts[#parts + 1] = rec.checkpointSkips .. ' skip' .. (rec.checkpointSkips == 1 and '' or 's')
    end
    if race.checkpointSkipWarningsAllowed > 0 and (rec.checkpointWarningsUsed or 0) > 0 then
      parts[#parts + 1] = string.format('W %d/%d', rec.checkpointWarningsUsed,
        race.checkpointSkipWarningsAllowed)
    end
    if (rec.limitHits or 0) > 0 then
      local why = {}
      if (rec.limitWarn or 0) > 0 then
        why[1] = string.format('W %d/%d', rec.limitWarn, race.trackLimitWarnings)
      end
      -- Its own seconds, where they are not all of the time penalty below.
      if (rec.limitPen or 0) > 0 and rec.limitPen ~= rec.penaltySeconds then
        why[#why + 1] = string.format('+%.1fs', rec.limitPen)
      end
      parts[#parts + 1] = rec.limitHits .. ' off track'
        .. (#why > 0 and ' (' .. table.concat(why, ', ') .. ')' or '')
    end
    if (rec.penaltySeconds or 0) > 0 then
      parts[#parts + 1] = string.format('+%.1fs', rec.penaltySeconds)
    end
    if (rec.penaltyServed or 0) > 0 then
      parts[#parts + 1] = string.format('%.1fs served in pit', rec.penaltyServed)
    end
    if rec.pitMissed then parts[#parts + 1] = 'pit stop not served' end
    if (rec.liftsServed or 0) > 0 then parts[#parts + 1] = rec.liftsServed .. ' lift served' end
    if (rec.liftsConverted or 0) > 0 then
      parts[#parts + 1] = rec.liftsConverted .. ' lift converted'
    end
    if (rec.liftsToBlack or 0) > 0 then
      parts[#parts + 1] = rec.liftsToBlack .. ' lift to black flag'
    end
    if (rec.liftOwed or 0) > 0 then parts[#parts + 1] = rec.liftOwed .. ' lift owed' end
    if (rec.cutLaps or 0) > 0 then
      parts[#parts + 1] = rec.cutLaps .. ' cut lap' .. (rec.cutLaps == 1 and '' or 's')
    end
    return #parts > 0 and table.concat(parts, ', ') or '-'
  end
  local distance = raceDistance()
  -- A timed race's distance is the laps it ran; a lap race says so if cut short.
  local ran = not race.pointToPoint and (race.raceMode ~= 'laps' or leaderLaps < distance)

  add('==================================================')
  add(' RACE MANAGER - SESSION RESULTS')
  -- When the race closed: a corrected copy keeps its date (review.lua).
  add(' ' .. os.date('%Y-%m-%d %H:%M:%S', race.closedAt))
  local standing = race.reviewLine and race.reviewLine()
  if standing then add(' ' .. standing) end
  add(string.format(' Race distance: %s%s%s | Drivers: %d',
    raceLengthLabel(distance),
    race.racePaceLapRun and ' + pace lap (not counted in Laps)' or '',
    ran and string.format(', %d lap%s run', leaderLaps, leaderLaps == 1 and '' or 's') or '',
    #final))
  if race.drafting == false then add(' Drafting: off') end
  -- A distance that moved during the race, and why.
  if (race.extraLaps or 0) ~= 0 then
    local byControl = race.extraLaps - race.extraCaution - race.extraGwc
    local why = {}
    if race.extraCaution > 0 then
      why[#why + 1] = string.format('+%d for caution laps in the last %d', race.extraCaution, race.cautionLastLaps)
    end
    if race.extraGwc > 0 then
      why[#why + 1] = string.format('+%d for green-white-checkered (%d restart%s)', race.extraGwc,
        race.gwcTried, race.gwcTried == 1 and '' or 's')
    end
    if byControl ~= 0 then why[#why + 1] = string.format('%+d by race control', byControl) end
    add(' Distance changed during the race: ' .. table.concat(why, ', '))
  end
  -- Cautions, which explain a finishing order that looks wrong.
  if race.cautionCount > 0 then
    local used = race.cautionRulesUsed
    add(string.format(' Cautions: %d, over %d lap%s (%s)',
      race.cautionCount, race.cautionLapsTotal, race.cautionLapsTotal == 1 and '' or 's',
      (used.call and used.line) and 'frozen at the call, and raced back to the line'
        or used.call and 'frozen at the call' or 'raced back to the line'))
    -- What a steward needs: who passed whom under yellow, and whether the
    -- place went back before the green.
    for _, p in ipairs(race.cautionPasses) do
      add(string.format('   Passed under caution: %s on %s, lap %d%s (%s)',
        p.passer, p.passed, p.lap, p.underRed and ', under the red flag' or '',
        p.pitted and 'not owed: pitted' or p.resetTail and 'not owed: reset to the tail'
          or p.ruled and 'not owed: race control placed them'
          or p.restored and 'given back' or 'NOT given back'))
    end
    -- Stops under caution, and where each car rejoined.
    for _, c in ipairs(race.cautionPits) do
      add(string.format('   %s under caution %d: %s, lap %d, rejoined %s',
        c.drove and 'Drove through the pits' or 'Pitted', c.caution, c.name,
        c.lap, c.behind and ('behind ' .. c.behind)
          or c.behind == false and 'at the head of their lap' or 'not at all (session ended)'))
    end
    -- Laps handed back, so a lead-lap finish that was not all driven says so.
    for _, c in ipairs(race.lapCredits) do
      local cars = {}
      for _, car in ipairs(c.cars) do
        cars[#cars + 1] = string.format('%s +%d lap%s%s', car.name, car.laps,
          car.laps == 1 and '' or 's',
          car.forfeit and ' (NOT credited: not at the tail)' or '')
      end
      add(string.format('   %s, caution %d: %s',
        c.rule == 'laps back' and 'Laps back'
          or c.rule == 'race control' and 'Race control' or 'Free pass', c.caution,
        table.concat(cars, ', ')))
    end
  end
  add(string.format(' Regulations: resets %s | joker lap %s',
    race.maxResets < 0 and 'unlimited'
      or (race.maxResets == 0 and 'not allowed' or tostring(race.maxResets) .. ' per driver'),
    race.jokerEnabled and ('required exactly once' .. (race.jokerLap1 and ', lap 1 open' or '')
      .. ', a second run ' .. race.jokerExtraText()) or 'disabled'))
  -- A free start, as the race ran it (race.freeStartRun, set at GO).
  if race.freeStartRun then add(' Start: free, a jump start ' .. race.jumpStartText()) end
  if race.resetPenalty then add(' Reset penalty: ' .. penalties.resetPenaltyText()) end
  -- Mandatory pit stops, as the race ran them (race.pitStopRun, set at GO).
  local pitRule = race.pitStopRun
  if (pitRule.required or 0) > 0 then
    add(string.format(' Mandatory pit stops: %d, one per lap; missed: %s', pitRule.required,
      pitRule.missed == 'time' and string.format('+%.1fs per stop', pitRule.seconds)
        or 'disqualified'))
  end
  -- The checkpoint skip and track limits rules, when on (a plain race exports
  -- as always).
  if skipsOn or limitsOn then
    local function warnings(w)
      return w == 0 and 'no warnings' or (w .. ' warning' .. (w == 1 and '' or 's'))
    end
    local lift = race.checkpointSkipPenaltyType ~= 'time' and (penalties.liftBlackInForce()
      and string.format(' (lift within %ds or a black flag)', race.checkpointSkipLiftWindow)
      or string.format(' (lift within %ds or +%.1fs)', race.checkpointSkipLiftWindow,
        race.checkpointSkipPenaltySeconds)) or ''
    if skipsOn then
      add(string.format(' Checkpoint skips: %s, then %s per skipped checkpoint%s',
        warnings(race.checkpointSkipWarningsAllowed), penalties.skipCostText(1), lift))
    end
    if limitsOn then
      add(string.format(' Track limits: %s, then %s each time off the track with %d%% of the speed kept%s',
        warnings(race.trackLimitWarnings), penalties.skipCostText(1), race.trackLimitKeep, lift))
    end
    local pm = penalties.pitServeMode()
    if pm == 'required' then
      add(string.format(' Penalty seconds: served in the pits within %d lap%s, or disqualified',
        race.checkpointSkipPitLaps, race.checkpointSkipPitLaps == 1 and '' or 's'))
    elseif pm == 'optional' then
      add(' Penalty seconds: could be served in the pits')
    end
  end
  -- Race control's rulings: black flags and disqualifications, in order.
  if #race.stewardLog > 0 then
    add(string.format(' Race control (black flags: stop %ds, within %d lap%s):', race.blackFlagSeconds,
      race.blackFlagLaps, race.blackFlagLaps == 1 and '' or 's'))
    for _, e in ipairs(race.stewardLog) do
      add(string.format('   %s: %s %s', e.after and 'After the race' or 'Lap ' .. e.lap, e.name, e.what))
    end
  end
  if race.closedHow then add(' Ended: ' .. race.closedHow) end
  add('==================================================')
  add('')
  -- Only when somebody ran a lap in it: a race can have had none.
  local qualified = false
  for _, rec in ipairs(quali) do
    if rec.qualiBest or (rec.qualiLaps or 0) > 0 then qualified = true break end
  end
  if qualified then
    add('--- QUALIFYING RESULTS ---')
    -- The lap limit counts TIMED laps; the out lap is said separately.
    add(string.format(' Format: %s%s%s%s',
      race.ghostQuali and (race.ghostQualiInvisible and 'ghost mode, rivals invisible' or 'ghost mode')
        or 'standard',
      race.qualiOutLapRun and ', out lap not timed' or '',
      race.qualiLapLimit > 0 and (', ' .. race.qualiLapLimit .. ' timed lap limit') or '',
      race.qualiTimeLimit > 0 and (', ' .. race.qualiTimeLimit .. 's limit') or ''))
    add(string.format('%-5s %-22s %-10s %s', 'Pos', 'Driver', 'Best Lap', 'Laps'))
    for i, rec in ipairs(quali) do
      local tag = (i == 1 and rec.qualiBest) and '  << POLE POSITION' or ''
      -- Laps with a track cut on them were run but not timed.
      local cut = (rec.qualiCutLaps or 0) > 0
        and string.format(' (%d cut, not timed)', rec.qualiCutLaps) or ''
      add(string.format('P%-4d %-22s %-10s %-5d%s%s%s',
        i, displayName(rec), fmtLap(rec.qualiBest), rec.qualiLaps or 0, cut, M.aliasNote(rec), tag))
    end
    add('')
  end
  add('--- RACE RESULTS ---')
  -- Regulation columns only when armed, so a plain race exports as always.
  -- "lap 4", or "lap 4 x2" for a car that took it twice: as wide as the widest.
  local function jokerCell(rec)
    local n = rec.jokerTaken or 0
    if n == 0 then return 'missed' end
    return 'lap ' .. tostring(rec.jokerLap or '?') .. (n > 1 and (' x' .. n) or '')
  end
  local jokerW = 7
  for _, rec in ipairs(final) do jokerW = math.max(jokerW, #jokerCell(rec)) end
  local jokerCol  = race.jokerEnabled and string.format(' %-' .. jokerW .. 's', 'Joker') or ''
  local resetCol  = race.maxResets >= 0 and string.format(' %-6s', 'Resets') or ''
  -- The class column, only when one was run, read off the classification (what
  -- was RUN; a retag after the flag must not rewrite it).
  local classed = false
  for _, rec in ipairs(final) do
    if rec.class then classed = true break end
  end
  local classCol = classed and string.format(' %-12s', 'Class') or ''
  -- Last: its cells are as long as there is to say.
  local skipCol = (skipsOn or limitsOn) and ' Track cuts' or ''
  -- Counted mandatory stops, while the rule ran: "1/2".
  local pitsOn  = (pitRule.required or 0) > 0
  local pitsCol = pitsOn and string.format(' %-6s', 'Pits') or ''
  -- 'Race Time' is padded only when a column follows it.
  local tail = classCol .. jokerCol .. resetCol .. pitsCol .. skipCol
  add(string.format('%-5s %-6s %-22s %-10s %-9s %-5s %s%s',
    'Pos', 'Start', 'Driver', 'Best Lap', 'Laps Led', 'Laps',
    tail ~= '' and string.format('%-' .. timeW .. 's', 'Race Time') or 'Race Time', tail))
  local awards = M.sessionAwards(final)
  for i, rec in ipairs(final) do
    local excluded   = rec.status == 'dsq'
    local classified = rec.finishTime ~= nil and not excluded
    local pos, finish
    if excluded then
      pos, finish = 'DSQ', rec.outReason or 'Disqualified'
    elseif classified then
      pos, finish = 'P' .. i, finishCell(rec)
    else
      -- A DNF keeps the place it was running in, in the reason text (the Pos
      -- column is fixed width). Finishers stay above every retirement.
      pos = 'DNF'
      finish = (rec.outReason or 'DNF')
        .. (rec.heldPos and (' (was P' .. rec.heldPos .. ')') or '')
    end
    local tag = (i == 1 and classified) and '  << RACE WINNER' or ''
    local jokerVal = race.jokerEnabled and string.format(' %-' .. jokerW .. 's', jokerCell(rec)) or ''
    -- Blocked attempts appended ("3/3+2").
    local resetVal = race.maxResets >= 0
      and string.format(' %-6s', string.format('%d/%d%s', rec.resets or 0, race.maxResets,
        (rec.resetsBlocked or 0) > 0 and ('+' .. rec.resetsBlocked) or '')) or ''
    -- "GT3 P2" in one cell; an unclassified driver in a classed race gets "-".
    local classVal = classed and string.format(' %-12s',
      rec.class and (rec.class .. (rec.classPos and (' P' .. rec.classPos) or ''))
        or '-') or ''
    local skipVal = (skipsOn or limitsOn) and (' ' .. skipCell(rec)) or ''
    local pitsVal = pitsOn and string.format(' %-6s',
      string.format('%d/%d', rec.pitCounted or 0, pitRule.required)) or ''
    add(string.format('%-5s %-6s %-22s %-10s %-9d %-5d %-' .. timeW .. 's%s%s%s%s%s%s%s',
      pos, rec.gridPos and ('P' .. rec.gridPos) or '-',
      displayName(rec), fmtLap(rec.raceBest), rec.lapsLed or 0, lapsRun(rec), finish,
      classVal, jokerVal, resetVal, pitsVal, skipVal, M.aliasNote(rec), tag))
  end
  if #final == 0 then add('(no drivers)') end
  -- PER-CLASS RESULTS: a league running two classes publishes two results. The
  -- overall order above stays the truth on the road. Same classification, walked
  -- once per class.
  if classed then
    local order, seen = {}, {}
    for _, rec in ipairs(final) do
      if rec.class and not seen[rec.class] then
        seen[rec.class] = true
        order[#order + 1] = rec.class
      end
    end
    -- Classes in the order their leading car finished.
    for _, cls in ipairs(order) do
      add('')
      add('--- CLASS: ' .. cls .. ' ---')
      add(string.format('%-5s %-6s %-22s %-10s %-5s %s',
        'Pos', 'Start', 'Driver', 'Best Lap', 'Laps', 'Race Time'))
      local n = 0
      for _, rec in ipairs(final) do
        if rec.class == cls then
          n = n + 1
          local finish
          if rec.status == 'dsq' then
            finish = rec.outReason or 'Disqualified'
          elseif rec.finishTime then
            finish = finishCell(rec)
          else
            finish = (rec.outReason or 'DNF')
              .. (rec.classPos and (' (was P' .. rec.classPos .. ' in class)') or '')
          end
          local cpos = (rec.status == 'dsq') and 'DSQ'
            or (rec.finishTime and ('P' .. (rec.classPos or n)) or 'DNF')
          add(string.format('%-5s %-6s %-22s %-10s %-5d %s%s',
            cpos, rec.gridPos and ('P' .. rec.gridPos) or '-',
            displayName(rec), fmtLap(rec.raceBest), lapsRun(rec), finish,
            (n == 1 and rec.finishTime) and '  << CLASS WINNER' or ''))
        end
      end
    end
    add('')
  end
  -- The award lines, omitted when there is no answer.
  local halfRec = awards.halfWayPid and players[awards.halfWayPid] or nil
  local hcRec   = awards.hardChargerPid and players[awards.hardChargerPid] or nil
  if halfRec or hcRec then add('') end
  if halfRec then
    add(string.format(' HALF-WAY LEADER: %s  (led at lap %d of %d)',
      displayName(halfRec), awards.halfWayLap, race.totalLaps))
  end
  if hcRec then
    add(string.format(' HARD CHARGER: %s  (P%d -> P%d, %+d place%s)',
      displayName(hcRec), awards.hardChargerFrom, awards.hardChargerTo,
      awards.hardChargerGain, awards.hardChargerGain == 1 and '' or 's'))
  end
  -- Hits between cars, in a race that scored them (hits.lua).
  for _, l in ipairs(race.hitsResults and race.hitsResults('race', final) or {}) do add(l) end
  -- The championship round, from the cup module (one copy of its arithmetic).
  local cupLines = cup.resultsLines(cupRound, banked)
  for _, l in ipairs(cupLines or {}) do add(l) end
  add('')
  local text = table.concat(lines, '\n') .. '\n'
  -- Last, so whatever reads the tables above finds them where they were.
  local laps = CFG.lapsInResults and race.lapsResults and race.lapsResults(quali, final) or {}
  if #laps == 0 then return text end
  return text .. table.concat(laps, '\n') .. '\n',
    text .. ' The lap times are left out of this copy: it was too large to send with them.\n\n'
end

-- ---------------------------------------------------------------------------
-- Where the text goes
-- ---------------------------------------------------------------------------
local function ensureResultsDir()
  makeDirectory(M.DIR)
end

-- The results folder as an absolute path, resolved ONCE (on Windows it shells
-- out, and is asked on every admin broadcast). nil rather than a guess.
local resultsAbsPath = nil
local resultsAbsAsked = false
function M.folderPath()
  if resultsAbsAsked then return resultsAbsPath end
  resultsAbsAsked = true
  local cwd
  if package.config:sub(1, 1) == '\\' then
    cwd = race.hostTools and race.hostTools.cwd() or nil
  else
    -- No pwd: a game host sees no process. The shell that started BeamMP left
    -- PWD, trusted only with ServerConfig.toml in it (BeamMP can change folder).
    local pwd = os.getenv('PWD')
    local f = type(pwd) == 'string' and pwd ~= '' and io.open(pwd .. '/ServerConfig.toml', 'r')
    if f then f:close(); cwd = pwd end
  end
  if type(cwd) == 'string' and cwd ~= '' then
    cwd = cwd:gsub('%s+$', '')
    -- Forward slashes; the backslash as a char code (one escape from a
    -- string that does not compile).
    resultsAbsPath = cwd:gsub(string.char(92), '/'):gsub('/$', '')
      .. '/' .. M.DIR
  end
  print('[PhoenixRM] Results folder: ' .. tostring(resultsAbsPath or M.DIR))
  return resultsAbsPath
end

-- A timestamped path that never overwrites (_2, _3 within one second).
local function uniqueResultsPath(prefix)
  local base = M.DIR .. '/' .. os.date(prefix .. '_%Y-%m-%d_%H-%M-%S')
  local path = base .. '.txt'
  local n = 1
  while true do
    local f = io.open(path, 'r')
    if not f then return path end
    f:close()
    n = n + 1
    path = base .. '_' .. n .. '.txt'
  end
end

-- The name a session's results go under: the server file's own when one was
-- written, else a dated one of the same shape (an admin's copy keeps only
-- names of that shape: see raceManager.onResultsFile).
function M.fileName(prefix, path)
  if path then
    -- Basename only; the separator built from a char code.
    local base = path:gsub(string.char(92), '/'):match('([^/]+)$')
    if base then return base end
  end
  return os.date(prefix .. '_%Y-%m-%d_%H-%M-%S') .. '.txt'
end

local function listResultFiles()
  local names = {}
  for _, name in ipairs(listDirectory(M.DIR)) do
    if name:match('%.txt$') then names[#names + 1] = name end
  end
  return names
end

function M.clear()
  local removed = 0
  for _, name in ipairs(listResultFiles()) do
    if removeFile(M.DIR .. '/' .. name) then removed = removed + 1 end
  end
  return removed
end

-- A copy to every logged-in admin, written into their own BeamNG folder (race
-- admins often have no access to the box). Capped: one BeamMP event must carry
-- it; over the cap `brief` goes instead, and without one they are told so.
-- Returns how many it went to.
local MAX_RESULTS_PUSH = 60000

function M.sendToAdmins(name, text, brief)
  if type(text) ~= 'string' or text == '' then return 0 end
  if #text > MAX_RESULTS_PUSH and brief then text = brief end
  local n = 0
  for pid in pairs(authenticatedPlayers) do n = n + 1 end
  if n == 0 then return 0 end
  if #text > MAX_RESULTS_PUSH then
    for pid in pairs(authenticatedPlayers) do
      MP.SendChatMessage(pid, '[PhoenixRM] Results were too large to send to your PC ('
        .. #text .. ' bytes)'
        .. (CFG.saveResultsOnServer and '; the server copy is complete.' or '.'))
    end
    print('[PhoenixRM] Results not sent to admins: ' .. #text .. ' bytes over the '
      .. MAX_RESULTS_PUSH .. ' limit')
    return 0
  end
  for pid in pairs(authenticatedPlayers) do
    MP.TriggerClientEvent(pid, 'RM_ResultsFile', Util.JsonEncode({
      name = name, text = text }))
  end
  print(string.format('[PhoenixRM] Results "%s" sent to %d admin(s), %d bytes',
    name, n, #text))
  return n
end

-- Write `text` into the results folder: `appendText` added to `appendPath`
-- while that file is still there, else `text` as a new dated file. The path,
-- or nil and why.
function M.writeFile(prefix, text, appendPath, appendText)
  ensureResultsDir()
  local path, mode, body = appendPath, 'a', appendText
  if path then
    local probe = io.open(path, 'r')
    if probe then probe:close() else path = nil end
  end
  if not path then path, mode, body = uniqueResultsPath(prefix), 'w', text end
  local f, err = io.open(path, mode)
  if not f then return nil, tostring(err) end
  f:write(body)
  f:close()
  return path
end

-- One session's results to wherever the Admin panel sends them. `prefix` names
-- the file (results, derby_results, drag_results). Returns what became of
-- them, for the chat line and for Discord, which attaches `text`:
-- { name, text, path = the server's file or nil, sent = admin copies, err }.
-- `rerun` is the stopped race a restart's results go under; `brief` the text for
-- an admin's copy that cannot be sent whole.
function M.save(prefix, text, rerun, brief)
  local out = { text = text, sent = 0 }
  if CFG.saveResultsOnServer then
    out.path, out.err = M.writeFile(prefix, text, rerun and rerun.path,
      rerun and rerun.appendText)
  end
  -- The server file's name; else a rerun keeps the stopped race's, so an
  -- admin's copy of that race is replaced by the one holding both.
  out.name = out.path and M.fileName(prefix, out.path)
    or (rerun and rerun.name) or M.fileName(prefix)
  if CFG.copyResultsToAdmins then out.sent = M.sendToAdmins(out.name, text, brief) end
  return out
end

-- Said to the admins logged in when a session's results were kept nowhere:
-- not on the server, on no PC, not posted to Discord. A night's results are
-- gone once the next session starts, so this is never left unsaid.
function M.noteUnsaved(out, posted)
  if posted or (out and (out.path or (out.sent or 0) > 0)) then return end
  local msg = '[PhoenixRM] These results were not saved anywhere. To keep them, turn on '
    .. 'Save results on the Admin panel (on the server, on admins\' PCs)'
    .. (CFG.onlineFeatures and ' or post them to Discord.' or '.')
  for pid in pairs(authenticatedPlayers) do MP.SendChatMessage(pid, msg) end
  print('[PhoenixRM] Results not saved: Save results is off and nothing was posted to Discord')
end

M.RESTART_BANNER = '\n##################################################\n'
  .. ' RESTART: the race above was stopped and run again. This is the rerun.\n'
  .. '##################################################\n\n'

-- A race's results again, once race control has ruled on it or they became
-- final (review.lua): over the ones in `out`, on the server and on the admins'
-- PCs. The server's file only while it still holds what was written there, so a
-- hand edit is never lost: the new text then gets a file of its own. `banked` is
-- the race's cup round (cup.lua), or nil.
function M.again(out, banked)
  out = out or {}
  local new = { above = out.above, aboveBrief = out.aboveBrief, appended = out.appended, path = out.path,
    name = out.name, sent = 0 }
  local own, brief = buildResultsText(banked and banked.round, banked)
  new.text = (out.above or '') .. own
  if brief or out.aboveBrief then new.brief = (out.aboveBrief or out.above or '') .. (brief or own) end
  if new.path or CFG.saveResultsOnServer then
    local f = new.path and io.open(new.path, 'r')
    local there = f and f:read('a')
    if f then f:close() end
    if not new.path or (there and there ~= out.text) then
      ensureResultsDir()
      new.path = uniqueResultsPath('results')
      new.name = M.fileName('results', new.path)
    end
    local w, err = io.open(new.path, 'w')
    if w then
      w:write(new.text)
      w:close()
    else
      new.err = tostring(err)
      print('[PhoenixRM] Failed to write results: ' .. new.err)
    end
  end
  new.name = new.name or M.fileName('results')
  if CFG.copyResultsToAdmins then new.sent = M.sendToAdmins(new.name, new.text, new.brief) end
  return new
end

function M.write(cupRound)
  local own, brief = buildResultsText(cupRound)
  -- A RERUN GOES UNDER THE RACE IT REPLACES, so a restart can never leave one
  -- of the two unaccounted for. The stopped race's results ride in memory
  -- (race.appendTo), so every copy holds both: the server's file has the rerun
  -- added to it, or both written to a new one if that file has gone.
  local prior = race.appendTo
  race.appendTo = nil
  local banner = M.RESTART_BANNER
  local text = prior and (prior.text .. banner .. own) or own
  if prior and (prior.brief or brief) then
    brief = (prior.brief or prior.text) .. banner .. (brief or own)
  end
  local out = M.save('results', text, prior and {
    path = prior.path, name = prior.name, appendText = banner .. own }, brief)
  out.appended, out.brief = prior ~= nil, brief
  out.above = prior and prior.text .. banner or nil
  out.aboveBrief = prior and prior.brief and prior.brief .. banner or nil
  race.lastResults = out
  return out
end

-- ---------------------------------------------------------------------------
-- Admin events
-- ---------------------------------------------------------------------------
local function installHandlers()
  -- Clear Results Cache: delete every saved results file. ADMIN ONLY (the
  -- league's only record, no undo); a race director's local copies are cleared on
  -- the client.
  function RM_onClearResults(pid)
    if not auth.requireFull(pid) then return end
    local ok, removed = pcall(M.clear)
    if not ok then
      print('[PhoenixRM] Failed to clear results cache: ' .. tostring(removed))
      return
    end
    local msg = string.format('[PhoenixRM] Results cache cleared by %s (%d file%s removed from %s)',
      MP.GetPlayerName(pid) or pid, removed, removed == 1 and '' or 's', M.DIR)
    MP.SendChatMessage(-1, msg)
    print(msg)
  end

  -- SAVE RESULTS: where a closing session's results go, `server` (the results
  -- folder) and `admins` (a copy to each logged-in admin's PC). Both off as
  -- shipped. And `laps`, whether a race's file has every lap: on. ADMIN ONLY, as
  -- Clear Results Cache is: turning the server copy off decides what a league
  -- keeps. Written to config.json, so it survives a restart.
  function RM_onSetResultsSave(pid, rawData)
    if not auth.requireFull(pid) then return end
    local data = adminPayload(pid, rawData)
    if not data then return end
    local said = {}
    if type(data.server) == 'boolean' and data.server ~= CFG.saveResultsOnServer then
      CFG.saveResultsOnServer = data.server
      said[#said + 1] = 'on the server ' .. (data.server and 'on' or 'off')
    end
    if type(data.admins) == 'boolean' and data.admins ~= CFG.copyResultsToAdmins then
      CFG.copyResultsToAdmins = data.admins
      said[#said + 1] = 'on admins\' PCs ' .. (data.admins and 'on' or 'off')
    end
    if type(data.laps) == 'boolean' and data.laps ~= CFG.lapsInResults then
      CFG.lapsInResults = data.laps
      said[#said + 1] = 'every lap ' .. (data.laps and 'on' or 'off')
    end
    if #said > 0 then
      local kept = config.save()
      print('[PhoenixRM] Save results: ' .. table.concat(said, ', ') .. ' by '
        .. (MP.GetPlayerName(pid) or pid)
        .. (kept and '' or ' (config.json could not be written: it reverts on restart)'))
    end
    -- Every admin's panel, so a second one does not show the old switches.
    for adminPid in pairs(authenticatedPlayers) do broadcastState(adminPid) end
  end
end

function M.init(h)
  race, players, progress, lapFirsts = h.race, h.players, h.progress, h.lapFirsts
  authenticatedPlayers, CFG, auth, config = h.authenticatedPlayers, h.CFG, h.auth, h.config
  cup, penalties = h.cup, h.penalties
  adminPayload, aliasOf, broadcastState = h.adminPayload, h.aliasOf, h.broadcastState
  displayName, fmtLap, listDirectory = h.displayName, h.fmtLap, h.listDirectory
  makeDirectory, raceDistance = h.makeDirectory, h.raceDistance
  raceLengthLabel, raceOrderLess, removeFile = h.raceLengthLabel, h.raceOrderLess, h.removeFile
  M.DIR = h.DATA_DIR .. '/results'
  resultsAbsPath, resultsAbsAsked = nil, false
  installHandlers()
end

return M
