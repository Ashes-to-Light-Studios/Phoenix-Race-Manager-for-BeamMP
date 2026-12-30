-- PhoenixRM: PENALTIES: checkpoint skips, track limits, resets, missed pit stops,
-- black flags, and the time race control adds.
--
-- Seconds from every rule join rec.penaltySeconds (missed pit stops their own
-- rec.pitStopPenalty), so the board, the classification, the results file and
-- Discord count them one way. The state is on `race` and on the records.
--
-- NOTHING GLOBAL AT FILE SCOPE. "penalties" sorts after "main", so BeamMP runs
-- this file on its own after main.lua has loaded it, and a file-scope handler
-- would replace the initialised one. The handlers come from init().

local M = {}

-- main.lua's, from init().
local race, players, CFG
local adminPayload, broadcastState, clearGhost, decodeNumber, displayName
local driversOnTrack, finishSession, forceSpectate, isQualiSession, onTrack, pidKey
local requireAuth, sessionRunning, sessionUnderWay

-- ---------------------------------------------------------------------------
-- The tallies
-- ---------------------------------------------------------------------------
-- A new session's checkpoint-skip tallies: Generate Grid (both kinds of
-- driver) and GO. `quali` also clears qualifying's cut laps, which belong to
-- qualiBest and so are cleared where it is.
function M.clear(rec, quali)
  rec.checkpointWarningsUsed = 0
  rec.penaltySeconds = 0
  rec.liftOwed = 0
  rec.checkpointSkips = 0
  rec.cutPen = 0
  rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = nil, nil, nil
  rec.liftsServed, rec.liftsConverted, rec.liftsToBlack = 0, 0, 0
  rec.blackFlags, rec.blackServed, rec.blackConverted = 0, 0, 0
  rec.penaltyServed, rec.pitServeBy, rec.pitMissed = 0, nil, nil
  rec.pitStopAt, rec.pitServing = nil, nil
  rec.resetPen, rec.resetOwed, rec.resetServeBy, rec.resetRecent = 0, 0, nil, nil
  rec.cutLaps = 0
  rec.cutOnLap, rec.skipSeen = nil, nil
  rec.limitWarn, rec.limitHits, rec.limitPen = 0, 0, 0
  rec.limitLap, rec.limitAt = nil, nil
  M.dropBlack(rec)
  if quali then rec.qualiCutLaps = 0 end
end

-- Take a black flag down without a ruling: a new session, a retirement.
function M.dropBlack(rec)
  rec.blackFlag, rec.blackBy, rec.blackWhy = nil, nil, nil
  rec.blackStopAt, rec.blackServing, rec.blackStopCount = nil, nil, nil
end

-- ---------------------------------------------------------------------------
-- CHECKPOINT SKIPS: warnings, penalties and the lift-off
-- ---------------------------------------------------------------------------
-- The CLIENT sees a cut, because only it has the car: crossing a gate up to
-- CFG.checkpointSkipMaxGates ahead of the one it is due moves it on past that
-- gate and reports RM_CheckpointSkip. The SERVER rules on it: warnings first,
-- then the admin's penalty. The ruling lands on the driver's own row, which the
-- client reads for its HUD, as the blue flag and ucPassed do (no event of its
-- own: a client binds its server events once per game session).

-- Checkpoint skips and track limits share the penalty, its serving and the cut
-- lap, so those run with either rule on.
function M.cutRulesOn()
  return race.enableCheckpointSkipPenalty or race.trackLimits
end

-- What `n` penalised skips cost, in words: '+5.0s', 'lift 3.0s', or both.
function M.skipCostText(n)
  n = n or 1
  local timePart = string.format('+%.1fs', n * race.checkpointSkipPenaltySeconds)
  local liftPart = n == 1 and string.format('lift %.1fs', race.checkpointSkipLiftSeconds)
    or string.format('lift %d x %.1fs', n, race.checkpointSkipLiftSeconds)
  if race.checkpointSkipPenaltyType == 'lift' then return liftPart end
  if race.checkpointSkipPenaltyType == 'liftAndTime' then return timePart .. ' and ' .. liftPart end
  return timePart
end

-- Put `n` penalties on a car: the seconds, the lift, or both, and the window to
-- serve each in. `tally` is the rule's own count of its seconds on the record.
function M.charge(rec, n, tally)
  if n <= 0 then return end
  local kind = race.checkpointSkipPenaltyType
  if kind ~= 'lift' then
    local add = n * race.checkpointSkipPenaltySeconds
    rec.penaltySeconds = (rec.penaltySeconds or 0) + add
    rec[tally] = (rec[tally] or 0) + add
  end
  if kind ~= 'time' then
    -- The lift being served is timed from the first one owed.
    if (rec.liftOwed or 0) <= 0 then rec.liftFrom = race.time end
    rec.liftOwed     = (rec.liftOwed or 0) + n
    rec.liftDeadline = race.time + race.checkpointSkipLiftWindow   -- restarts on each penalty
    rec.liftWindowLeft = race.checkpointSkipLiftWindow
  end
  if kind ~= 'lift' then M.owePitTime(rec) end
end

-- What that charge tells the driver, after `head`: what they did.
function M.chargeText(head, n, allowed)
  local kind = race.checkpointSkipPenaltyType
  local tail = allowed > 0 and ' (warnings used up)' or ''
  local lift = n == 1 and string.format('%.1fs', race.checkpointSkipLiftSeconds)
    or string.format('%d x %.1fs', n, race.checkpointSkipLiftSeconds)
  local seconds = n * race.checkpointSkipPenaltySeconds
  if kind == 'lift' then
    return string.format('%s: LIFT OFF THE THROTTLE for %s within %ds%s', head, lift,
      race.checkpointSkipLiftWindow, tail)
  elseif kind == 'liftAndTime' then
    return string.format('%s: +%.1fs and LIFT OFF for %s%s', head, seconds, lift, tail)
  end
  return string.format('%s: +%.1fs penalty%s', head, seconds, tail)
end

-- And race control, added to the list `out`.
function M.chargeRuling(out, n)
  if n <= 0 then return end
  local kind = race.checkpointSkipPenaltyType
  if kind ~= 'lift' then
    out[#out + 1] = string.format('+%.1fs', n * race.checkpointSkipPenaltySeconds)
  end
  if kind ~= 'time' then
    out[#out + 1] = n == 1 and string.format('lift %.1fs owed', race.checkpointSkipLiftSeconds)
      or string.format('lift %d x %.1fs owed', n, race.checkpointSkipLiftSeconds)
  end
end

-- Was the lap this crossing completes cut? The client's flag on RM_Lap, or a
-- skip or a track limits report on the lap. Never with both rules off, so a lap
-- is scored exactly as it always was.
function M.lapWasCut(rec, rawData)
  if not M.cutRulesOn() then return false end
  if rec.cutOnLap ~= nil and rec.cutOnLap == rec.currentLap then return true end
  if type(rawData) ~= 'string' or rawData == '' then return false end
  local ok, data = pcall(Util.JsonDecode, rawData)
  return ok and type(data) == 'table' and (data.cut == true or data.cut == 1)
end

-- And why, for the driver.
function M.cutReason(rec)
  local limits = rec.limitLap ~= nil and rec.limitLap == rec.currentLap
  return (limits or not race.enableCheckpointSkipPenalty) and 'you left the track on it'
    or 'you skipped a checkpoint on it'
end

-- An owed lift that can no longer be served becomes time: the serve window ran
-- out, or the car took the flag. Returns the seconds added.
function M.convertLift(rec, why)
  local n = rec.liftOwed or 0
  if n <= 0 then return 0 end
  -- Under 'black' it is a black flag where a stall can serve one. At the flag
  -- there is no stop left to make, so it is time.
  if why ~= 'at the flag' and M.liftBlackInForce()
     and M.raiseBlack(rec, race.blackFlagSeconds, 'Lift not served') then
    rec.liftsToBlack = (rec.liftsToBlack or 0) + n
    rec.liftOwed, rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = 0, nil, nil, nil
    return 0
  end
  local add = n * race.checkpointSkipPenaltySeconds
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  rec.cutPen = (rec.cutPen or 0) + add
  rec.liftsConverted = (rec.liftsConverted or 0) + n
  rec.liftOwed, rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = 0, nil, nil, nil
  M.owePitTime(rec)
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Lift not served: +%.1fs penalty%s', add,
    onTrack(rec) and M.pitServeHint() or ''))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s lift converted to +%.1fs (%s)',
    displayName(rec), add, why or 'not served'))
  return add
end

-- ---------------------------------------------------------------------------
-- SERVING PENALTY SECONDS IN THE PITS (checkpointSkipPitServe)
-- ---------------------------------------------------------------------------
-- The stop is the client's, like every pit stop: RM_PitStop starts it and
-- RM_PenaltyServed ends it, and the server times the two on its own clock.

-- The rule in force. 'required' needs stalls on a loaded layout: without them
-- it would disqualify cars that had nowhere to stop, so it runs as 'optional'.
function M.pitServeMode()
  if not M.cutRulesOn() then return 'off' end
  local m = race.checkpointSkipPitServe
  if m == 'required' and race.pitStalls() == 0 then return 'optional' end
  return m == 'optional' and 'optional' or (m == 'required' and 'required' or 'off')
end

-- How a time penalty's line ends while serving is on.
function M.pitServeHint()
  local m = M.pitServeMode()
  if m == 'required' then
    local n = race.checkpointSkipPitLaps
    return string.format(' - serve it in the pits within %d lap%s', n, n == 1 and '' or 's')
  end
  return m == 'optional' and ' - serve it in the pits to clear it' or ''
end

-- Penalty seconds were added to a car still racing: under 'required' the
-- window starts again, as a new lift restarts its own.
function M.owePitTime(rec)
  if M.pitServeMode() ~= 'required' or not onTrack(rec) or rec.pitMissed then return end
  if (rec.penaltySeconds or 0) <= 0 then return end
  rec.pitServeBy = (rec.currentLap or 0) + race.checkpointSkipPitLaps
end

-- The window closed with seconds still owed. The car races on and is ruled
-- out at the flag (M.pitRuling), as a missed joker is.
function M.missPit(rec)
  rec.pitServeBy, rec.pitMissed = nil, true
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Penalty not served in the pits '
    .. 'within %d lap%s: disqualified at the flag', race.checkpointSkipPitLaps,
    race.checkpointSkipPitLaps == 1 and '' or 's'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s did not serve %.1fs in '
    .. 'the pits in time: disqualified at the flag', displayName(rec), rec.penaltySeconds or 0))
end

-- ---------------------------------------------------------------------------
-- THE RESET PENALTY (race.resetPenalty)
-- ---------------------------------------------------------------------------
-- A reset is a repair and a refuel for nothing. With this rule on, one under green
-- costs resetPenaltySeconds on the race time, served in a pit stall as the rule says.
-- Under a caution it costs the TAIL OF ITS OWN LAP instead: what the seconds would
-- be worth with the field bunched up.
--
-- The seconds join penaltySeconds, so everything counts them as any other. resetOwed
-- is the part still to serve UNDER THIS RULE, with its own window (resetServeBy):
-- turning a reset rule on must not start disqualifying track cuts. A stop serves
-- resetOwed, or every second owed where the cut rule serves too.

-- The serving in force: 'required' needs a stall to stop in, so without one
-- it runs as 'optional', as the cut rule does. 'off' with no seconds to serve.
function M.resetServeMode()
  if not race.resetPenalty or (race.resetPenaltySeconds or 0) <= 0 then return 'off' end
  local m = race.resetPenaltyServe
  if m == 'required' then return race.pitStalls() > 0 and 'required' or 'optional' end
  return m == 'optional' and 'optional' or 'off'
end

-- How a reset penalty's line ends: where the seconds can go.
function M.resetServeHint()
  local m = M.resetServeMode()
  if m == 'required' then
    local n = race.resetPenaltyLaps
    return string.format(' - serve it in the pits within %d lap%s', n, n == 1 and '' or 's')
  end
  return m == 'optional' and ' - serve it in the pits to clear it' or ''
end

-- The rule in one line, for the results header and the console.
function M.resetPenaltyText()
  local parts = {}
  local sec = race.resetPenaltySeconds or 0
  if sec <= 0 then
    parts[1] = 'no time'
  else
    local m = M.resetServeMode()
    parts[1] = string.format('+%.1fs', sec) .. (m == 'required'
      and string.format(', served in the pits within %d lap%s or disqualified',
        race.resetPenaltyLaps, race.resetPenaltyLaps == 1 and '' or 's')
      or m == 'optional' and ', could be served in the pits' or '')
  end
  if race.resetPenaltyTail then
    parts[#parts + 1] = string.format('under caution the tail of their lap (and resets %ds '
      .. 'before the call)', race.resetTailBefore or 0)
  end
  return table.concat(parts, '; ')
end

-- Penalty seconds a stop beginning now may serve: every second owed while the
-- cut rule serves them, else only the reset rule's.
function M.pitServable(rec)
  local pen = rec.penaltySeconds or 0
  if pen <= 0 or rec.pitMissed then return 0 end
  if M.pitServeMode() ~= 'off' then return pen end
  return math.min(pen, rec.resetOwed or 0)
end

-- resetOwed never exceeds the seconds on the time: race control taking time
-- off, or a stop serving it, takes it off this first.
function M.trimResetOwed(rec, served)
  local owed = (rec.resetOwed or 0) - (served or 0)
  owed = math.min(owed, rec.penaltySeconds or 0)
  if owed < 0.05 then owed = 0 end
  rec.resetOwed = owed
  if owed == 0 then rec.resetServeBy = nil end
end

-- A reset reported by a client inside its allowance (RM_onVehicleReset). In a
-- race under way, by a car racing: not on the grid, on the pace lap, or on
-- the way to the line after being put in.
function M.resetFor(rec)
  if not race.resetPenalty or race.sessionKind ~= 'race' or race.phase ~= 'racing' then return end
  if rec.status ~= 'racing' or race.pacing or rec.joinOut then return end
  if race.resetPenaltyTail and (race.caution or race.cautionPending) then
    M.resetToTail(rec)
    return
  end
  M.resetTimePenalty(rec)
end

-- The seconds, and the window to serve them in. `why` is said when this is not
-- the reset itself (a car not at the tail when the green fell).
function M.resetTimePenalty(rec, why)
  local add = race.resetPenaltySeconds or 0
  local tail = why and (' (' .. why .. ')') or ''
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  rec.resetPen = (rec.resetPen or 0) + add
  local mode = M.resetServeMode()    -- 'off' with no seconds set
  local owed = 0
  if mode ~= 'off' then
    owed = add
    rec.resetOwed = (rec.resetOwed or 0) + add
    -- Each penalty starts the window again from its own lap, as a cut's does.
    if mode == 'required' and not rec.pitMissed then
      rec.resetServeBy = (rec.currentLap or 0) + race.resetPenaltyLaps
    end
  end
  -- What a caution called in the next few seconds takes back: the crash it
  -- was called for (M.resetCautionCalled). With no seconds set too: those
  -- cars still go to the tail. Not one with a `why`: that is already a
  -- caution's own ruling.
  if not why then
    local keep = {}
    for _, r in ipairs(rec.resetRecent or {}) do
      if race.time - r.at <= (race.resetTailBefore or 0) then keep[#keep + 1] = r end
    end
    keep[#keep + 1] = { at = race.time, sec = add, owed = owed }
    rec.resetRecent = keep
  end
  if add <= 0 then
    race.stewardNote(rec, 'reset: no time set' .. tail)
    return
  end
  race.tellDriver(rec, string.format('RESET PENALTY: +%.1fs%s%s', add, tail, M.resetServeHint()))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset: +%.1fs%s',
    displayName(rec), add, tail))
  race.stewardNote(rec, string.format('reset: +%.1fs%s', add, tail))
end

-- A stop window closed with the reset's seconds still owed: disqualified at
-- the flag (M.pitRuling), as for a cut's.
function M.missResetPit(rec)
  rec.resetServeBy, rec.pitMissed = nil, true
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Reset penalty not served in the pits '
    .. 'within %d lap%s: disqualified at the flag', race.resetPenaltyLaps,
    race.resetPenaltyLaps == 1 and '' or 's'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s did not serve a reset '
    .. 'penalty (%.1fs) in the pits in time: disqualified at the flag', displayName(rec),
    rec.resetOwed or 0))
  race.stewardNote(rec, 'reset penalty not served in the pits')
end

-- The reset window, from RM_Tick: laps on the server's count, so nothing to
-- pause. Not while a stop serving it is held (a stop that never reported back
-- stops counting as held after 15 s).
function M.resetTick()
  if race.sessionKind ~= 'race' then return end
  local changed = false
  for _, rec in pairs(players) do
    if rec.resetServeBy and onTrack(rec) and (rec.currentLap or 0) > rec.resetServeBy then
      local held = rec.pitStopAt and race.time - rec.pitStopAt < (rec.pitServing or 0) + 15
      if not held then
        if (rec.resetOwed or 0) > 0 and not rec.pitMissed then
          M.missResetPit(rec)
        else
          rec.resetServeBy = nil
        end
        changed = true
      end
    end
  end
  if changed then broadcastState() end
end

-- RESET UNDER CAUTION: the tail of its own lap. Placed at once where its
-- caution place is set; otherwise when it is (racing back to the line, or in
-- the pits: caution.lock and caution.pitRejoinSlot call M.sendToTail).
function M.resetToTail(rec)
  if race.caution and rec.cautionPos and not rec.pitRejoin then
    M.sendToTail(rec)
    return
  end
  if rec.resetTailDue then return end
  rec.resetTailDue = true
  race.tellDriver(rec, rec.pitRejoin
    and 'RESET UNDER CAUTION: you restart at the tail of your lap, from where you rejoin'
    or  'RESET UNDER CAUTION: you restart at the tail of your lap, once your place locks at the line')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset under caution: '
    .. 'to the tail of their lap.', displayName(rec)))
  race.stewardNote(rec, 'reset under caution: to the tail')
end

-- To the back of its lap on the frozen board (cautionSeq only grows, so the
-- next stamp is the last place of its lap group), and out of the pass watch
-- both ways until it is there on the road (caution.checkTail). Every car that
-- resets goes back in the order it reset. Race control can still place it
-- (caution.place), which settles it.
function M.sendToTail(rec)
  local said = rec.resetTailDue
  rec.resetTailDue = nil
  race.cautionSeq = race.cautionSeq + 1
  rec.cautionPos  = race.cautionSeq
  -- Sent to the tail for this caution: a car locking after it still goes
  -- ahead of it (M.keepTailBehind).
  rec.cautionTail = true
  -- A car owed laps is dropping to the tail already, and caution.checkTail is
  -- watching it for that.
  if not rec.lapsOwed then
    rec.resetTail = true
    rec.tailSeen, rec.tailBehind = nil, nil
  end
  rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
  for _, other in pairs(players) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  -- Passes on it and by it are moot: it restarts behind all of them.
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and (p.passedId == rec.id or p.passerId == rec.id) then
      p.restored, p.resetTail = true, true
      local passer = players[p.passerId]
      if passer and passer.ucPass then passer.ucPass[p.passedId] = nil end
      if p.passedId == rec.id and passer then
        MP.SendChatMessage(passer.id, string.format('[PhoenixRM] No need to give the place '
          .. 'back to %s: they reset and restart at the tail.', displayName(rec)))
      end
    end
  end
  if said then
    MP.SendChatMessage(rec.id, '[PhoenixRM] RESET UNDER CAUTION: you are at the back of '
      .. 'your lap on the board. Drop back behind the last car of your lap and hold it '
      .. 'until the green.')
    return
  end
  race.tellDriver(rec, 'RESET UNDER CAUTION: you restart at the tail of your lap')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset under caution: '
    .. 'to the tail of their lap.', displayName(rec)))
  race.stewardNote(rec, 'reset under caution: to the tail')
end

-- RACING BACK TO THE LINE, cars lock one by one and each takes the next
-- stamp, which would put it behind a car already sent to the tail. So after
-- each lock the cars sent there take new stamps behind it, in their order.
function M.keepTailBehind()
  local tail = {}
  for _, other in pairs(players) do
    if other.cautionTail and other.cautionPos then tail[#tail + 1] = other end
  end
  if #tail == 0 then return end
  table.sort(tail, function (a, b) return a.cautionPos < b.cautionPos end)
  for _, other in ipairs(tail) do
    race.cautionSeq = race.cautionSeq + 1
    other.cautionPos = race.cautionSeq
  end
end

-- There: the tail of its lap on the road. Watched for passes from here.
function M.resetAtTail(rec)
  rec.resetTail, rec.tailSeen, rec.tailBehind = nil, nil, nil
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] IN POSITION: you restart P%d at the '
    .. 'tail of your lap. Hold it until the green.', rec.position or 0))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s is at the tail after '
    .. 'their reset.', displayName(rec)))
end

-- Not there when the green fell: the reset costs the time instead, as it
-- would have under green.
function M.resetTailMissed(rec)
  rec.resetTail, rec.tailSeen, rec.tailBehind = nil, nil, nil
  MP.SendChatMessage(rec.id, '[PhoenixRM] GREEN FLAG: you were not at the tail of your lap '
    .. 'after your reset under caution, so the reset penalty applies instead.')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s was not at the tail at '
    .. 'the green after a reset under caution.', displayName(rec)))
  M.resetTimePenalty(rec, 'not at the tail at the green')
end

-- A CAUTION WAS JUST CALLED. Cautions are called by hand, a few seconds after
-- the crash, and the cars in it have usually reset by then: under green, so
-- each was given the seconds. The tail is the caution's ruling for a reset,
-- so those penalties are taken back and every car that reset in the
-- resetTailBefore seconds before the call goes to the tail with the rest.
function M.resetCautionCalled()
  if not race.resetPenalty or not race.resetPenaltyTail then return end
  local window = race.resetTailBefore or 0
  -- In the order they reset, which is the order they go to the back.
  local crash = {}
  for _, rec in pairs(players) do
    local back, owed, first = 0, 0, nil    -- first: nil with no reset to rule on
    for _, r in ipairs(rec.resetRecent or {}) do
      if race.time - r.at <= window then
        back, owed, first = back + r.sec, owed + r.owed, first or r.at
      end
    end
    rec.resetRecent = nil
    -- Already served, or taken off by race control: not there to give back, and
    -- taking it anyway would come off another penalty.
    local still = math.min(owed, rec.resetOwed or 0)
    back = back - (owed - still)
    if first and onTrack(rec) then
      crash[#crash + 1] = { rec = rec, back = back, owed = still, at = first }
    end
  end
  table.sort(crash, function (a, b) return a.at < b.at end)
  for _, c in ipairs(crash) do
    local rec, back = c.rec, c.back
    if back > 0 then
      rec.penaltySeconds = math.max(0, (rec.penaltySeconds or 0) - back)
      if rec.penaltySeconds < 0.05 then rec.penaltySeconds = 0 end
      rec.resetPen = math.max(0, (rec.resetPen or 0) - back)
      M.trimResetOwed(rec, c.owed)
      race.tellRaceControl(string.format('[PhoenixRM] Race control: %s reset just before the '
        .. 'caution: %.1fs taken back, to the tail instead.', displayName(rec), back))
      race.stewardNote(rec, string.format('reset before the caution: %.1fs taken back', back))
      MP.SendChatMessage(rec.id, string.format('[PhoenixRM] CAUTION: your reset penalty '
        .. '(%.1fs) is taken back. You restart at the tail of your lap instead.', back))
    end
    M.resetToTail(rec)
  end
  if #crash > 0 then broadcastState() end
end

-- A CAUTION WITHDRAWN before it went official (RM_onSetFlag): nobody restarts
-- at a tail, so a reset waiting to go there costs the seconds after all. Left
-- due, the next caution would send the car back for a reset it had forgotten.
function M.resetCautionWithdrawn()
  for _, rec in pairs(players) do
    if rec.resetTailDue then
      rec.resetTailDue = nil
      if onTrack(rec) then M.resetTimePenalty(rec, 'caution withdrawn') end
    end
  end
end

-- ---------------------------------------------------------------------------
-- MANDATORY PIT STOPS (race.pitStopsRequired)
-- ---------------------------------------------------------------------------
-- A race may require N stops, at most one counted per lap: two stalls on one
-- visit is one stop. A finisher short of N is disqualified at the flag, or
-- given pitStopPenaltySeconds per missing stop, as the admin chose. Like
-- Required serving, it needs stalls: with none it does not run, so nobody is
-- ruled out for having nowhere to stop.

-- The number a race starting now would require: 0 for qualifying, a drag
-- strip, or a layout with no stalls.
function M.stopsRequiredNow()
  if race.sessionKind ~= 'race' or race.dragStrip then return 0 end
  if race.pitStalls() == 0 then return 0 end
  return race.pitStopsRequired or 0
end

-- The number in force: the race's own once it has started, else the preview.
function M.stopsActive()
  if sessionUnderWay() or race.phase == 'finished' then
    return race.pitStopRun.required or 0
  end
  return M.stopsRequiredNow()
end

-- "2 pit stops required, one per lap: missing one disqualifies at the flag"
function M.stopRuleText()
  local r = race.pitStopRun
  return string.format('%d pit stop%s required, one per lap: %s', r.required,
    r.required == 1 and '' or 's',
    r.missed == 'time' and string.format('each one missed adds %.1fs', r.seconds)
      or 'missing one disqualifies at the flag')
end

-- A stop began (RM_onPitStop). It counts if the rule is running and this car
-- has not already had one counted on this lap.
function M.countStop(rec)
  local need = race.pitStopRun.required or 0
  if race.sessionKind ~= 'race' or need <= 0 then return end
  local lap = rec.currentLap or 0
  if rec.pitLastLap == lap then
    MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Same lap as your last stop: '
      .. 'not counted (%d of %d required stops made)', rec.pitCounted or 0, need))
    return
  end
  rec.pitLastLap = lap
  rec.pitCounted = (rec.pitCounted or 0) + 1
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Pit stop %d of %d done%s',
    rec.pitCounted, need, rec.pitCounted >= need and ': all required stops made' or ''))
end

-- Every time penalty on a car, as ONE figure: checkpoint skips and missed
-- mandatory stops add up. The classification adds them (progress.flagTime);
-- this is how the results file says it (discord.lua the same). '' with none, else
-- "(+5.0s pen)", "(+30.0s pit)", or "(+35.0s pen incl. 30.0s pit)".
function M.note(rec)
  local pen, pit = rec.penaltySeconds or 0, rec.pitStopPenalty or 0
  if pen > 0 and pit > 0 then
    return string.format('(+%.1fs pen incl. %.1fs pit)', pen + pit, pit)
  end
  if pen > 0 then return string.format('(+%.1fs pen)', pen) end
  if pit > 0 then return string.format('(+%.1fs pit)', pit) end
  return ''
end

-- A car took the flag (retireDriver). Short of the stops: time on now, before
-- its place is worked out, or marked for M.stopRuling. On top of any
-- checkpoint penalty already on the car, never instead of it.
function M.stopsAtFlag(rec)
  local r = race.pitStopRun
  local need = r.required or 0
  if need <= 0 then return end
  local missing = need - (rec.pitCounted or 0)
  if missing <= 0 then return end
  local what = string.format('%d required pit stop%s not made', missing, missing == 1 and '' or 's')
  if r.missed == 'time' then
    rec.pitStopPenalty = missing * r.seconds
    -- With other time penalties on the car too (checkpoint skips, a black
    -- flag converted at the flag), the driver hears the total.
    local pen = rec.penaltySeconds or 0
    local all = pen > 0 and string.format(' (%.1fs of time penalties in all)',
      pen + rec.pitStopPenalty) or ''
    MP.SendChatMessage(rec.id, string.format('[PhoenixRM] %s: +%.1fs on your race time%s',
      what, rec.pitStopPenalty, all))
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s finished with %s: +%.1fs%s',
      displayName(rec), what, rec.pitStopPenalty, all))
  else
    rec.pitStopsShort = true
    MP.SendChatMessage(rec.id, '[PhoenixRM] ' .. what .. ': disqualified at the flag')
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s finished with %s: '
      .. 'disqualified', displayName(rec), what))
  end
end

-- finishSession, beside M.pitRuling. Returns how many were ruled out.
function M.stopRuling()
  local n = 0
  for _, rec in pairs(players) do
    if rec.status == 'finished' and rec.pitStopsShort then
      rec.status = 'dsq'
      rec.outReason = 'Disqualified - Pit Stop Not Made'
      n = n + 1
      print(string.format('[PhoenixRM] Pit stop ruling: %s %s (%d of %d)', rec.name,
        rec.outReason, rec.pitCounted or 0, race.pitStopRun.required or 0))
    end
  end
  return n
end

-- finishSession, after the joker ruling. Returns how many were ruled out.
function M.pitRuling()
  local n = 0
  for _, rec in pairs(players) do
    if rec.status == 'finished' and rec.pitMissed then
      rec.status = 'dsq'
      rec.outReason = 'Disqualified - Penalty Not Served'
      n = n + 1
      print(string.format('[PhoenixRM] Pit ruling: %s %s (%.1fs owed)', rec.name,
        rec.outReason, rec.penaltySeconds or 0))
    end
  end
  return n
end

-- A stop began: what it may serve is what is owed NOW. Anything added while
-- the car is held waits for the next stop.
function M.stopBegan(rec)
  rec.pitStopAt, rec.pitServing = nil, nil
  -- A black flag out is served by this stop whatever the pit rule. One raised
  -- while the car is held waits for the next.
  rec.blackStopAt, rec.blackServing, rec.blackStopCount = nil, nil, nil
  if race.sessionKind == 'race' and rec.blackFlag ~= nil then
    rec.blackStopAt, rec.blackServing = race.time, rec.blackFlag
    rec.blackStopCount = rec.blackFlags or 0
  end
  -- The cut rule's seconds, or the reset rule's (M.pitServable).
  if race.sessionKind ~= 'race' then return end
  local owed = M.pitServable(rec)
  if owed <= 0 then return end
  rec.pitStopAt, rec.pitServing = race.time, owed
end

-- The penalty seconds half of a stop. The seconds served, or nil.
function M.servePitSeconds(rec, claimed)
  if not rec.pitStopAt then return nil end
  local from, owed = rec.pitStopAt, rec.pitServing or 0
  rec.pitStopAt, rec.pitServing = nil, nil
  if not claimed or claimed ~= claimed or claimed <= 0 then return nil end
  local served = math.min(claimed, owed, rec.penaltySeconds or 0)
  if served <= 0 then return nil end
  if race.time - from < served - 0.5 then
    print(string.format('[PhoenixRM] %s: %.1fs served %.1fs after the stop began: ignored',
      rec.name, served, race.time - from))
    return nil
  end
  rec.penaltySeconds = (rec.penaltySeconds or 0) - served
  if rec.penaltySeconds < 0.05 then rec.penaltySeconds = 0 end
  rec.penaltyServed = (rec.penaltyServed or 0) + served
  if rec.penaltySeconds == 0 then rec.pitServeBy = nil end
  -- A reset's seconds are served first: they are the ones on a window of a lap.
  M.trimResetOwed(rec, served)
  local left = rec.penaltySeconds > 0
    and string.format(' (%.1fs still owed)', rec.penaltySeconds) or ''
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Penalty served: %.1fs%s', served, left))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s served %.1fs in the pits%s',
    displayName(rec), served, left))
  return served
end

-- THE SERVE WINDOW, from RM_Tick. It runs on GREEN-FLAG RUNNING only: under a
-- caution, a caution called, a red or the pace lap it pauses, which is the
-- deadline moving with the clock (as greenAt does under red). Expired, the lift
-- becomes time. `liftWindowLeft` is the board's countdown.
function M.skipTick(dt, paused)
  if not M.cutRulesOn() or isQualiSession() then return end
  local changed = false
  for _, rec in pairs(players) do
    if rec.liftDeadline and onTrack(rec) then
      if paused then
        rec.liftDeadline = rec.liftDeadline + dt
      elseif race.time >= rec.liftDeadline then
        M.convertLift(rec, 'the serve window ran out')
        changed = true
      end
      if rec.liftDeadline then
        rec.liftWindowLeft = math.floor(math.max(rec.liftDeadline - race.time, 0) * 10 + 0.5) / 10
      end
    end
    -- A pit window is laps, on the server's own count: past its last lap with
    -- seconds still owed, it is missed. Not while a stop serving it is held; a
    -- stop that never reported back stops counting as held after 15 s.
    local held = rec.pitStopAt and race.time - rec.pitStopAt < (rec.pitServing or 0) + 15
    if rec.pitServeBy and onTrack(rec) and not held
       and (rec.currentLap or 0) > rec.pitServeBy then
      if (rec.penaltySeconds or 0) > 0 then M.missPit(rec) else rec.pitServeBy = nil end
      changed = true
    end
  end
  if changed then broadcastState() end
end

-- ---------------------------------------------------------------------------
-- BLACK FLAGS AND DISQUALIFICATION (race control)
-- ---------------------------------------------------------------------------
-- A black flag is served by a stop in a pit stall: the usual stop plus its
-- seconds, held by the client (pit.blackOwed) and timed here as penalty
-- seconds are. Past blackBy unserved, the car is disqualified at once. All of
-- it rides the driver row: no new event reaches a client. Race sessions only.

-- The usual stop's hold (the client's PIT_HOLD_SEC): what a black flag left
-- open at the flag costs on top of its own seconds.
M.BLACK_STOP_SEC = 5

-- An unserved lift can be a black flag only where a stall can serve it.
function M.liftBlackInForce()
  return race.checkpointSkipLiftUnserved == 'black' and race.pitStalls() > 0
end

-- Raise one, or add to the one out: one stop serves both, and the window
-- starts again. true, or nil and why not.
function M.raiseBlack(rec, seconds, why, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'black flags are for a running race'
  end
  if not onTrack(rec) then return nil, displayName(rec) .. ' is not on track' end
  if race.pitStalls() == 0 then
    return nil, 'the loaded layout has no pit stalls to serve one in'
  end
  local n = tonumber(seconds)
  if not n or n ~= n then n = race.blackFlagSeconds end
  n = math.min(math.max(math.floor(n), 0), 120)
  why = why or 'Race control'
  local stacked = rec.blackFlag ~= nil
  rec.blackFlag = math.min((rec.blackFlag or 0) + n, 240)
  rec.blackBy   = (rec.currentLap or 0) + race.blackFlagLaps
  rec.blackWhy  = why
  rec.blackFlags = (rec.blackFlags or 0) + 1
  -- blackBy counts crossings: the pace lap is in it.
  local name, shown = displayName(rec), race.boardLap(rec, rec.blackBy)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] BLACK FLAG for %s: %s', name, why))
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] BLACK FLAG: stop in a pit stall for '
    .. '%ds by lap %d, or you are disqualified%s', rec.blackFlag, shown,
    stacked and ' (added to the one already out)' or ''))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s black flag, %ds by lap %d (%s%s)',
    name, rec.blackFlag, shown, why, by and (', by ' .. by) or ''))
  race.stewardNote(rec, string.format('black flag, %ds (%s)', n, why))
  return true
end

function M.clearBlack(rec, by)
  if rec.blackFlag == nil then return nil, displayName(rec) .. ' has no black flag out' end
  M.dropBlack(rec)
  MP.SendChatMessage(-1, '[PhoenixRM] Black flag withdrawn for ' .. displayName(rec))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s black flag withdrawn%s',
    displayName(rec), by and (' by ' .. by) or ''))
  race.stewardNote(rec, 'black flag withdrawn')
  return true
end

-- The stop held the flag it began with. Not sooner than it could have: the
-- usual stop is the client's, so only the seconds on top are checked, as for
-- penalty seconds. `also`: penalty seconds served in the same stop.
function M.serveBlack(rec, also)
  local from, owed, count = rec.blackStopAt, rec.blackServing or 0, rec.blackStopCount or 0
  rec.blackStopAt, rec.blackServing, rec.blackStopCount = nil, nil, nil
  if not from or rec.blackFlag == nil then return false end
  if race.time - from < owed + (also or 0) - 0.5 then
    print(string.format('[PhoenixRM] %s: black flag served %.1fs after the stop began: ignored',
      rec.name, race.time - from))
    return false
  end
  rec.blackServed = (rec.blackServed or 0) + 1
  -- RAISED AGAIN WHILE HELD: that one waits for the next stop. Counted, not
  -- read off the seconds left: a 0 second flag adds none and is still a flag.
  local raised = (rec.blackFlags or 0) > count
  local left = math.max(rec.blackFlag - owed, 0)
  if raised then rec.blackFlag = left else M.dropBlack(rec) end
  local more = raised and string.format(' (one raised during the stop is still out: %ds)', left) or ''
  MP.SendChatMessage(rec.id, '[PhoenixRM] Black flag served' .. (more ~= '' and more or ' - carry on'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s served the black flag%s',
    displayName(rec), more))
  race.stewardNote(rec, 'black flag served')
  return true
end

-- At the flag, still inside its window: its seconds and the stop it did not
-- make go on the race time, as unserved pit seconds do.
function M.convertBlack(rec)
  if rec.blackFlag == nil then return 0 end
  local add = rec.blackFlag + M.BLACK_STOP_SEC
  rec.penaltySeconds = (rec.penaltySeconds or 0) + add
  rec.blackConverted = (rec.blackConverted or 0) + 1
  M.dropBlack(rec)
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] Black flag not served by the flag: +%.1fs', add))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s black flag converted to +%.1fs '
    .. 'at the flag', displayName(rec), add))
  race.stewardNote(rec, string.format('black flag not served by the flag: +%.1fs', add))
  return add
end

-- Ruled out of the race: a car on track goes to spectate, one already home is
-- only reclassified. true (and 'ended' when it was the last car out, which
-- has broadcast), or nil and why not.
function M.disqualify(rec, reason, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'a driver can be disqualified only while a race is running'
  end
  local was = rec.status
  if was ~= 'racing' and was ~= 'finished' then
    return nil, displayName(rec) .. ' is not racing or home'
  end
  rec.status    = 'dsq'
  rec.outReason = 'Disqualified - ' .. (reason or 'Race Control')
  rec.liftOwed, rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = 0, nil, nil, nil
  M.dropBlack(rec)
  if was == 'racing' then
    if rec.heldPos == nil then rec.heldPos = rec.position or rec.gridPos end
    clearGhost(rec.id, 'driver disqualified')
    forceSpectate(rec.id, rec.outReason, 'race', nil, nil, 'dsq')
  end
  local name = displayName(rec)
  MP.SendChatMessage(-1, string.format('[PhoenixRM] %s DISQUALIFIED: %s', name, reason or 'Race Control'))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s disqualified (%s)%s', name,
    reason or 'Race Control', by and (' by ' .. by) or ''))
  race.stewardNote(rec, 'disqualified: ' .. (reason or 'Race Control'))
  print(string.format('[PhoenixRM] %s disqualified%s: %s', rec.name, by and (' by ' .. by) or '',
    rec.outReason))
  if was == 'racing' and driversOnTrack() == 0 then
    finishSession('every driver is home or out')
    return true, 'ended'
  end
  return true
end

-- From RM_Tick: a black flag past its last lap disqualifies. Not while a stop
-- serving it is held (the pit window's 15 s grace for a report never sent).
function M.blackTick()
  if race.sessionKind ~= 'race' then return end
  local out = nil
  for _, rec in pairs(players) do
    if rec.blackBy and onTrack(rec) and (rec.currentLap or 0) > rec.blackBy then
      local held = rec.blackStopAt
        and race.time - rec.blackStopAt < (rec.blackServing or 0) + (rec.pitServing or 0) + 15
      if not held then
        out = out or {}
        out[#out + 1] = rec
      end
    end
  end
  if not out then return end
  for _, rec in ipairs(out) do
    MP.SendChatMessage(rec.id, '[PhoenixRM] Black flag not served in time: disqualified')
    local _, ended = M.disqualify(rec, 'Black Flag Ignored')
    if ended then return end
  end
  broadcastState()
end

-- RACE CONTROL'S TIME PENALTY: seconds added to one driver's race time, or
-- taken off it. Added, they join the car's penalty seconds (a checkpoint skip's,
-- a jump start's), so everything that states a penalty says it, the
-- classification counts it, and Serve in pits covers it like any other. Taken
-- off, they come off the penalty seconds first, then a missed pit stop's: never
-- below none, so it is never a time bonus. A car racing or home, while the race
-- runs. true, or nil and why not.
function M.adjust(rec, seconds, why, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'time penalties can be given only while a race is running'
  end
  local n = tonumber(seconds)
  if not n or n ~= n or n == 0 or math.abs(n) > 600 then
    return nil, 'add or remove 0.1 to 600 seconds'
  end
  n = (n < 0 and -1 or 1) * math.floor(math.abs(n) * 10 + 0.5) / 10
  if n == 0 then return nil, 'add or remove 0.1 to 600 seconds' end
  local name = displayName(rec)
  if rec.status ~= 'racing' and rec.status ~= 'finished' then
    return nil, name .. ' is not racing or home'
  end
  local tail = why and (' (' .. why .. ')') or ''
  local pen, pit = rec.penaltySeconds or 0, rec.pitStopPenalty or 0
  if n > 0 then
    rec.penaltySeconds = pen + n
    M.owePitTime(rec)
    local total = rec.penaltySeconds + pit
    MP.SendChatMessage(-1, string.format('[PhoenixRM] TIME PENALTY for %s: +%.1fs%s',
      name, n, tail))
    race.tellDriver(rec, string.format('TIME PENALTY: +%.1fs%s', n,
      onTrack(rec) and M.pitServeHint() or ''))
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s +%.1fs time penalty%s, '
      .. '%.1fs in all%s', name, n, tail, total, by and (', by ' .. by) or ''))
    race.stewardNote(rec, string.format('+%.1fs time penalty%s', n, tail))
    print(string.format('[PhoenixRM] %s +%.1fs time penalty by race control%s', rec.name, n,
      by and (' (' .. by .. ')') or ''))
    return true
  end
  if pen + pit <= 0 then return nil, name .. ' has no time penalty to take off' end
  local off = math.min(-n, pen + pit)
  local fromPen = math.min(off, pen)
  rec.penaltySeconds = pen - fromPen
  if rec.penaltySeconds < 0.05 then rec.penaltySeconds = 0 end
  if rec.penaltySeconds == 0 then rec.pitServeBy = nil end
  -- Off a reset's seconds to serve first: race control has ruled on them.
  M.trimResetOwed(rec, fromPen)
  if off > fromPen then
    rec.pitStopPenalty = math.max(pit - (off - fromPen), 0)
    if rec.pitStopPenalty < 0.05 then rec.pitStopPenalty = 0 end
  end
  local left = (rec.penaltySeconds or 0) + (rec.pitStopPenalty or 0)
  local still = left > 0 and string.format('%.1fs still on', left) or 'none left'
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Time penalty taken off %s: -%.1fs%s',
    name, off, tail))
  race.tellDriver(rec, string.format('TIME PENALTY REMOVED: -%.1fs (%s)', off, still))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s -%.1fs time penalty%s, %s%s',
    name, off, tail, still, by and (', by ' .. by) or ''))
  race.stewardNote(rec, string.format('-%.1fs time penalty removed%s', off, tail))
  print(string.format('[PhoenixRM] %s -%.1fs time penalty by race control%s', rec.name, off,
    by and (' (' .. by .. ')') or ''))
  return true
end

-- ---------------------------------------------------------------------------
-- Client reports and admin events
-- ---------------------------------------------------------------------------
local function installHandlers()
  -- The client held the stop for the seconds it owed. Not watchable, but it
  -- cannot have been served sooner than that after the stop began.
  -- `black`: the stop held a black flag's seconds too (M.serveBlack).
  function RM_onPenaltyServed(pid, rawData)
    if not sessionRunning() or race.sessionKind ~= 'race' then return end
    local rec = players[pidKey(pid) or -1]
    if not onTrack(rec) then return end
    local claimed = decodeNumber(rawData, 'seconds')
    local black = false
    if rec.blackStopAt and type(rawData) == 'string' and rawData ~= '' then
      local ok, data = pcall(Util.JsonDecode, rawData)
      black = ok and type(data) == 'table' and (data.black == true or data.black == 1)
    end
    local served = M.servePitSeconds(rec, claimed)
    local blackServed = black and M.serveBlack(rec, served or 0)
    if served or blackServed then broadcastState() end
  end

  -- A client crossed a gate ahead of the one it was due. Ruled on once per
  -- (lap, gate), on the server's own lap count, and only in a running race.
  function RM_onCheckpointSkip(pid, rawData)
    if not race.enableCheckpointSkipPenalty or not sessionRunning() then return end
    local rec = players[pidKey(pid) or -1]
    if not onTrack(rec) or rec.joinOut then return end
    if type(rawData) ~= 'string' or rawData == '' then return end
    local ok, data = pcall(Util.JsonDecode, rawData)
    if not ok or type(data) ~= 'table' then return end
    local lap, to, skipped = tonumber(data.lap), tonumber(data.to), tonumber(data.skipped)
    if not (lap and to and skipped) then return end
    lap, to, skipped = math.floor(lap), math.floor(to), math.floor(skipped)
    -- Another lap than the server's is a stale report (as RM_onProgress).
    if lap ~= rec.currentLap then return end
    if skipped < 1 or skipped > CFG.checkpointSkipMaxGates then return end
    if to <= skipped or (race.slotCount > 0 and to > race.slotCount) then return end
    -- One crossing, one ruling: a report sent twice costs once.
    local key = string.format('%d:%d', lap, to)
    rec.skipSeen = rec.skipSeen or {}
    if rec.skipSeen[key] then return end
    rec.skipSeen[key] = true
    rec.cutOnLap = lap

    local first, last = to - skipped, to - 1
    local cps = first == last and ('CP ' .. first) or ('CPs ' .. first .. '-' .. last)
    local racingLap = race.boardLap(nil, lap)
    local name = displayName(rec)
    -- Qualifying throws the lap time away (RM_onLap) and nothing else; nobody is
    -- scored on a formation lap.
    if isQualiSession() or race.pacing then
      print(string.format('[PhoenixRM] %s skipped %s on lap %d: lap not timed, no penalty (%s)',
        rec.name, cps, racingLap, isQualiSession() and 'qualifying' or 'pace lap'))
      return
    end

    local remaining = math.max(0, race.checkpointSkipWarningsAllowed - (rec.checkpointWarningsUsed or 0))
    local warn      = math.min(skipped, remaining)
    local penalised = skipped - warn
    rec.checkpointWarningsUsed = (rec.checkpointWarningsUsed or 0) + warn
    rec.checkpointSkips        = (rec.checkpointSkips or 0) + skipped
    M.charge(rec, penalised, 'cutPen')

    -- The driver's line (the HUD says the same, off the row), race control's,
    -- and the console's.
    local allowed = race.checkpointSkipWarningsAllowed
    local msg
    if penalised == 0 then
      msg = string.format('Track Cut Warning (%d/%d) - next skip: %s',
        rec.checkpointWarningsUsed, allowed, M.skipCostText(1))
    elseif warn > 0 then
      msg = string.format('Track Cut: last warning used, %s for %d more checkpoint%s',
        M.skipCostText(penalised), penalised, penalised == 1 and '' or 's')
    else
      msg = M.chargeText(penalised == 1 and 'Checkpoint skipped'
        or (penalised .. ' checkpoints skipped'), penalised, allowed)
    end
    if penalised > 0 and race.checkpointSkipPenaltyType ~= 'lift' then msg = msg .. M.pitServeHint() end
    MP.SendChatMessage(rec.id, '[PhoenixRM] ' .. msg)

    local ruling = {}
    if warn > 0 then
      ruling[#ruling + 1] = string.format('warning %d/%d', rec.checkpointWarningsUsed, allowed)
    end
    M.chargeRuling(ruling, penalised)
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s skipped %s on lap %d: %s',
      name, cps, racingLap, table.concat(ruling, ', ')))
    broadcastState()
  end

  -- TRACK LIMITS: a client's car had every tire off the track and kept its speed.
  -- Only its own game can read the ground, so the report is taken at its word,
  -- once a second at most.
  function RM_onTrackLimit(pid, rawData)
    if not race.trackLimits or not sessionRunning() then return end
    local rec = players[pidKey(pid) or -1]
    if not onTrack(rec) or rec.joinOut or rec.outLap or race.pacing then return end
    if race.caution or race.cautionPending or race.flag ~= 'green' then return end
    if type(rawData) ~= 'string' or rawData == '' then return end
    local ok, data = pcall(Util.JsonDecode, rawData)
    if not ok or type(data) ~= 'table' then return end
    local lap, seconds, kept = tonumber(data.lap), tonumber(data.seconds), tonumber(data.kept)
    if not (lap and seconds and kept) then return end
    -- Another lap than the server's is a stale report (as RM_onProgress).
    if lap ~= rec.currentLap then return end
    if not (seconds > 0 and seconds <= 60) then return end
    if not (kept >= race.trackLimitKeep and kept <= 1000) then return end
    local since = rec.limitAt and race.time - rec.limitAt
    if since and since >= 0 and since < 1 then return end
    rec.limitAt = race.time
    local again = rec.limitLap == lap
    rec.cutOnLap, rec.limitLap = lap, lap

    if isQualiSession() then
      if not again then race.tellDriver(rec, 'TRACK LIMITS: this lap will not be timed') end
      return
    end

    local allowed = race.trackLimitWarnings
    rec.limitHits = (rec.limitHits or 0) + 1
    local ruling, msg = {}, nil
    if (rec.limitWarn or 0) < allowed then
      rec.limitWarn = (rec.limitWarn or 0) + 1
      ruling[1] = string.format('warning %d/%d', rec.limitWarn, allowed)
      msg = rec.limitWarn < allowed and string.format('TRACK LIMITS: warning %d/%d', rec.limitWarn, allowed)
        or string.format('TRACK LIMITS: last warning (%d/%d), next time: %s', rec.limitWarn, allowed,
          M.skipCostText(1))
    else
      M.charge(rec, 1, 'limitPen')
      M.chargeRuling(ruling, 1)
      msg = M.chargeText('TRACK LIMITS', 1, allowed)
        .. (race.checkpointSkipPenaltyType ~= 'lift' and M.pitServeHint() or '')
    end
    race.tellDriver(rec, msg)
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s off the track on lap %d '
      .. '(%.1fs, kept %d%% of their speed): %s', displayName(rec), race.boardLap(nil, lap), seconds,
      math.floor(kept + 0.5), table.concat(ruling, ', ')))
    broadcastState()
  end

  -- A client served one lift (liftSeconds off the throttle at racing speed under
  -- green). The client cannot be watched doing it, but it cannot have finished
  -- one sooner than that after it was owed: the client's countdown only pauses.
  function RM_onLiftServed(pid, rawData)
    if not M.cutRulesOn() or not sessionRunning() or isQualiSession() then return end
    local rec = players[pidKey(pid) or -1]
    if not onTrack(rec) or (rec.liftOwed or 0) <= 0 then return end
    if rec.liftFrom and race.time - rec.liftFrom < race.checkpointSkipLiftSeconds - 0.5 then
      print(string.format('[PhoenixRM] %s: lift served %.1fs after it was owed, '
        .. 'quicker than %.1fs: ignored', rec.name, race.time - rec.liftFrom,
        race.checkpointSkipLiftSeconds))
      return
    end
    rec.liftOwed    = rec.liftOwed - 1
    rec.liftsServed = (rec.liftsServed or 0) + 1
    if rec.liftOwed <= 0 then
      rec.liftOwed = 0
      rec.liftDeadline, rec.liftWindowLeft, rec.liftFrom = nil, nil, nil
    else
      -- The next one is timed from here.
      rec.liftFrom = race.time
    end
    MP.SendChatMessage(rec.id, '[PhoenixRM] Lift served - carry on')
    race.tellRaceControl(string.format('[PhoenixRM] Race control: %s lift served%s',
      displayName(rec), rec.liftOwed > 0 and string.format(' (%d more owed)', rec.liftOwed) or ''))
    broadcastState()
  end

  -- The reset penalty: { enabled, seconds, serve, laps, tail, before }, any of
  -- them. Locked once a session is under way, like every rule.
  function RM_onSetResetPenalty(pid, rawData)
    local data = adminPayload(pid, rawData, true)
    if not data then return end
    if type(data.enabled) == 'boolean' then race.resetPenalty = data.enabled end
    local n = tonumber(data.seconds)
    if n and n == n then race.resetPenaltySeconds = race.halfStep(n, 0, 60) end
    if data.serve == 'required' or data.serve == 'optional' or data.serve == 'off' then
      race.resetPenaltyServe = data.serve
    end
    n = tonumber(data.laps)
    if n and n == n then race.resetPenaltyLaps = math.min(math.max(math.floor(n), 1), 20) end
    if type(data.tail) == 'boolean' then race.resetPenaltyTail = data.tail end
    n = tonumber(data.before)
    if n and n == n then race.resetTailBefore = math.min(math.max(math.floor(n), 0), 60) end
    broadcastState()
    print('[PhoenixRM] Reset penalty set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ': '
      .. (race.resetPenalty and M.resetPenaltyText() or 'off'))
  end

  -- Track limits: { enabled, warnings, keep }, any of them. The penalty is the
  -- checkpoint skips' own.
  function RM_onSetTrackLimits(pid, rawData)
    local data = adminPayload(pid, rawData, true)
    if not data then return end
    if type(data.enabled) == 'boolean' then race.trackLimits = data.enabled end
    local n = tonumber(data.warnings)
    if n and n == n then race.trackLimitWarnings = math.floor(math.min(math.max(n, 0), 99)) end
    n = tonumber(data.keep)
    if n and n == n then race.trackLimitKeep = math.floor(math.min(math.max(n, 0), 100)) end
    broadcastState()
    print(string.format('[PhoenixRM] Track limits %s by %s: %d warning(s), then %s (%d%% of the speed kept)',
      race.trackLimits and 'ENABLED' or 'disabled', tostring(MP.GetPlayerName(pid) or pid),
      race.trackLimitWarnings, M.skipCostText(1), race.trackLimitKeep))
  end

  -- The admin's rules for the next session, every field in one event. Locked
  -- while one is under way, like every rule that changes how a lap is scored. A
  -- field left out keeps its value; every value is clamped.
  function RM_onSetCheckpointSkip(pid, rawData)
    if not requireAuth(pid) then return end
    if sessionUnderWay() then
      MP.SendChatMessage(pid, '[PhoenixRM] Checkpoint skip rules are locked while a session '
        .. 'is running. Change them before the next one.')
      broadcastState(pid)
      return
    end
    local data = adminPayload(pid, rawData, true)
    if not data then return end
    if data.enabled ~= nil then
      race.enableCheckpointSkipPenalty = data.enabled == true or data.enabled == 1
    end
    local n = tonumber(data.warnings)
    if n and n == n then
      race.checkpointSkipWarningsAllowed = math.min(math.max(math.floor(n), 0), 99)
    end
    if data.type == 'time' or data.type == 'lift' or data.type == 'liftAndTime' then
      race.checkpointSkipPenaltyType = data.type
    end
    n = tonumber(data.penaltySec)
    if n then race.checkpointSkipPenaltySeconds = race.halfStep(n, 0.5, 300) end
    n = tonumber(data.liftSec)
    if n then race.checkpointSkipLiftSeconds = race.halfStep(n, 0.5, 30) end
    n = tonumber(data.liftWindow)
    if n and n == n then
      race.checkpointSkipLiftWindow = math.min(math.max(math.floor(n), 5), 300)
    end
    if data.pitServe == 'off' or data.pitServe == 'optional' or data.pitServe == 'required' then
      race.checkpointSkipPitServe = data.pitServe
    end
    n = tonumber(data.pitLaps)
    if n and n == n then
      race.checkpointSkipPitLaps = math.min(math.max(math.floor(n), 1), 20)
    end
    if data.liftUnserved == 'time' or data.liftUnserved == 'black' then
      race.checkpointSkipLiftUnserved = data.liftUnserved
    end
    broadcastState()
    print(string.format('[PhoenixRM] Checkpoint skips %s by %s: %d warning(s), then %s '
      .. '(%.1fs, lift %.1fs within %ds or %s, pit serving %s within %d laps)',
      race.enableCheckpointSkipPenalty and 'ENABLED' or 'disabled',
      tostring(MP.GetPlayerName(pid) or pid), race.checkpointSkipWarningsAllowed,
      race.checkpointSkipPenaltyType, race.checkpointSkipPenaltySeconds,
      race.checkpointSkipLiftSeconds, race.checkpointSkipLiftWindow,
      race.checkpointSkipLiftUnserved == 'black' and 'a black flag' or 'time',
      race.checkpointSkipPitServe, race.checkpointSkipPitLaps))
  end

  -- The black flag rules for the next session: the stop's seconds and the laps
  -- to serve it in. Locked while one is under way, like every scoring rule.
  function RM_onSetBlackFlag(pid, rawData)
    if not requireAuth(pid) then return end
    if sessionUnderWay() then
      MP.SendChatMessage(pid, '[PhoenixRM] Black flag rules are locked while a session '
        .. 'is running. Change them before the next one.')
      broadcastState(pid)
      return
    end
    local data = adminPayload(pid, rawData, true)
    if not data then return end
    local n = tonumber(data.seconds)
    if n and n == n then race.blackFlagSeconds = math.min(math.max(math.floor(n), 0), 120) end
    n = tonumber(data.laps)
    if n and n == n then race.blackFlagLaps = math.min(math.max(math.floor(n), 1), 20) end
    broadcastState()
    print(string.format('[PhoenixRM] Black flags set by %s: stop %ds, within %d lap(s)',
      tostring(MP.GetPlayerName(pid) or pid), race.blackFlagSeconds, race.blackFlagLaps))
  end
end

function M.init(h)
  race, players, CFG = h.race, h.players, h.CFG
  adminPayload, broadcastState, clearGhost = h.adminPayload, h.broadcastState, h.clearGhost
  decodeNumber, displayName, driversOnTrack = h.decodeNumber, h.displayName, h.driversOnTrack
  finishSession, forceSpectate = h.finishSession, h.forceSpectate
  isQualiSession, onTrack, pidKey = h.isQualiSession, h.onTrack, h.pidKey
  requireAuth, sessionRunning = h.requireAuth, h.sessionRunning
  sessionUnderWay = h.sessionUnderWay
  installHandlers()
end

return M
